# frozen_string_literal: true

module Boards
  class Board < ActiveRecord::Base
    include ::AclTarget

    ACL_PERMISSIONS = Acl::Permissions.new(:view, :edit, :manage)

    self.table_name = "discourse_kanban_boards"
    self.ignored_columns = %w[
      base_filter_query
      show_activity_indicators
      allow_read_group_ids
      allow_write_group_ids
    ]

    has_many :columns,
             -> { order(:position, :id) },
             class_name: "Boards::Column",
             dependent: :destroy,
             inverse_of: :board
    has_many :cards, class_name: "Boards::Card", dependent: :destroy, inverse_of: :board
    has_many :history,
             -> { order(created_at: :asc) },
             class_name: "Boards::BoardHistory",
             inverse_of: :board
    belongs_to :archived_by, class_name: "User", optional: true
    belongs_to :created_by, class_name: "User"
    belongs_to :updated_by, class_name: "User", optional: true

    scope :open, -> { where(archived: false) }

    enum :card_style, { detailed: 0, simple: 1 }, default: :detailed

    MAX_DESCRIPTION_LENGTH = 1000
    DESCRIPTION_EXCERPT_LENGTH = 200
    MAX_LABELS = 20
    MAX_LABEL_TEXT_LENGTH = 30
    LABEL_COLOR_FORMAT = /\A(\h{3}|\h{6})\z/

    validates :name, :slug, presence: true
    validates :description_raw, length: { maximum: MAX_DESCRIPTION_LENGTH }
    validates :slug, uniqueness: true

    validate :validate_category_ids
    validate :validate_tag_ids
    validate :validate_labels, if: :will_save_change_to_labels?

    before_validation :normalize_slug
    before_validation :normalize_labels, if: :will_save_change_to_labels?
    before_save :cook_description, if: :description_raw_changed?

    def self.mandatory_acl
      [{ type: :group, id: Group::AUTO_GROUPS[:admins], permission: ACL_PERMISSIONS.manage }]
    end

    def self.banned_acl
      [
        {
          type: :group,
          id: Group::AUTO_GROUPS[:anonymous_users],
          permission: ACL_PERMISSIONS.manage,
        },
        {
          type: :group,
          id: Group::AUTO_GROUPS[:anonymous_users],
          permission: ACL_PERMISSIONS.edit,
        },
        # Essentially a legacy group ID, don't want anyone to use it.
        { type: :group, id: Group::AUTO_GROUPS[:everyone], permission: ACL_PERMISSIONS.manage },
        { type: :group, id: Group::AUTO_GROUPS[:everyone], permission: ACL_PERMISSIONS.edit },
        { type: :group, id: Group::AUTO_GROUPS[:everyone], permission: ACL_PERMISSIONS.view },
      ]
    end

    def self.loss_warning_permissions
      [ACL_PERMISSIONS.manage]
    end

    def archive_slug(date)
      base = "#{slug}-archived-#{date.strftime("%Y%m%d")}"
      candidate = base
      suffix = 1
      while self.class.where.not(id: id).exists?(slug: candidate)
        suffix += 1
        candidate = "#{base}-#{suffix}"
      end
      candidate
    end

    def old_slug_used?
      archived? && self.class.where.not(id: id).exists?(slug: original_slug)
    end

    def url
      "#{Discourse.base_url}/boards/#{slug}/#{id}"
    end

    def anonymous_can_read?
      permission_acl.group_has_permission?(
        Group::AUTO_GROUPS[:anonymous_users],
        ACL_PERMISSIONS.view,
      )
    end

    def logged_in_user_can_read?
      permission_acl.group_has_any_permission?(
        Group::AUTO_GROUPS[:logged_in_users],
        ACL_PERMISSIONS.values,
      )
    end

    def can_be_oneboxed?
      if SiteSetting.login_required
        logged_in_user_can_read?
      else
        anonymous_can_read?
      end
    end

    def description_excerpt
      return if description_cooked.blank?

      PrettyText.excerpt(
        description_cooked,
        DESCRIPTION_EXCERPT_LENGTH,
        strip_links: true,
        strip_images: true,
        text_entities: true,
        plain_hashtags: true,
        remap_emoji: true,
      ).presence
    end

    def unicode_name
      Emoji.gsub_emoji_to_unicode(name)
    end

    def reload(options = nil)
      @tags = nil
      @categories = nil
      super
    end

    def tags
      @tags ||= Tag.where(id: tag_ids).order(:name).to_a
    end

    def categories
      @categories ||= Category.where(id: category_ids).order(:name).to_a
    end

    def self.preload_tags(boards)
      preload_array_association(boards, :tag_ids, :@tags, Tag)
    end

    def self.preload_categories(boards)
      preload_array_association(boards, :category_ids, :@categories, Category)
    end

    def self.preload_array_association(records, ids_attr, ivar, klass)
      records = Array(records)
      return records if records.empty?

      all_ids = records.flat_map(&ids_attr).uniq
      records_by_id = all_ids.empty? ? {} : klass.where(id: all_ids).index_by(&:id)

      records.each do |record|
        sorted =
          record
            .public_send(ids_attr)
            .filter_map { |id| records_by_id[id] }
            .sort_by { |r| r.name.to_s }
        record.instance_variable_set(ivar, sorted)
      end

      records
    end
    private_class_method :preload_array_association

    def tag_names=(names)
      names = Array(names).select(&:present?)
      resolved = Tag.where(name: names).pluck(:name, :id).to_h
      missing = names - resolved.keys
      if missing.any?
        raise Discourse::InvalidParameters.new(
                I18n.t("boards.errors.unknown_tag_names", tag_names: missing.join(", ")),
              )
      end
      self.tag_ids = resolved.values
    end

    def label_tag_ids = labels.map { |label| label["tag_id"] }

    def has_constraints?
      category_ids.present? || tag_ids.present?
    end

    def lock_for_card_changes!
      lock!("FOR NO KEY UPDATE")
    end

    def resolve_constraint_fix(fix)
      return nil, [] if fix.blank?

      fix = fix.to_h.stringify_keys
      value = fix["category_id"].presence
      category_id = Integer(value.to_s, 10, exception: false) if value
      names = Array(fix["tag_names"]).uniq
      requested_ids = Tag.where(id: tag_ids, name: names).ids

      if (value && category_ids.exclude?(category_id)) || requested_ids.size != names.size
        raise Discourse::InvalidParameters.new(
                I18n.t("boards.errors.topic_does_not_match_constraints"),
              )
      end

      [category_id, requested_ids]
    end

    def matches_category?(topic)
      category_ids.blank? || category_ids.include?(topic.category_id)
    end

    def matches_tags?(topic)
      tag_ids.blank? || tag_ids.intersect?(topic.tag_ids)
    end

    def matches_constraints?(topic)
      matches_category?(topic) && matches_tags?(topic)
    end

    # Unfiltered boards accept manual placements but never add topics automatically.
    def topic_matches?(topic)
      has_constraints? && matches_constraints?(topic)
    end

    def first_matching_column(topic)
      all_matching_columns(topic).first
    end

    def all_matching_columns(topic)
      return [] unless topic_matches?(topic)

      topic_tag_id_set = topic.tag_ids.to_set
      columns.select { |c| c.tag_id.present? && topic_tag_id_set.include?(c.tag_id) }
    end

    private

    def cook_description
      self.description_raw = description_raw.presence
      self.description_cooked = description_raw.present? ? PrettyText.cook(description_raw) : nil
    end

    def normalize_slug
      return if archived? || (will_save_change_to_archived? && slug == original_slug_in_database)

      source = slug.presence || name
      self.slug = Slug.for(source) if source.present?
    end

    def normalize_id_array(values)
      Array(values).map(&:to_i).uniq.reject(&:zero?)
    end

    alias_method :normalize_group_array, :normalize_id_array

    def validate_category_ids
      return if category_ids.blank?

      self.category_ids = normalize_id_array(category_ids)
      existing = Category.where(id: category_ids).pluck(:id)
      missing = category_ids - existing
      return if missing.empty?

      errors.add(
        :base,
        I18n.t("boards.errors.unknown_category_ids", category_ids: missing.join(",")),
      )
    end

    def validate_tag_ids
      return if tag_ids.blank?

      self.tag_ids = normalize_id_array(tag_ids)
      existing = Tag.where(id: tag_ids).pluck(:id)
      missing = tag_ids - existing
      return if missing.empty?

      errors.add(:base, I18n.t("boards.errors.unknown_tag_ids", tag_ids: missing.join(",")))
    end

    def normalize_labels
      self.labels =
        (labels.is_a?(Array) ? labels : []).map do |label|
          label = label.is_a?(Hash) ? label.stringify_keys : {}
          {
            "tag_id" => label["tag_id"].to_i,
            "color" => label["color"].to_s.strip.delete_prefix("#"),
            "text" => label["text"].to_s.strip.presence,
          }
        end
    end

    def validate_labels
      if labels.size > MAX_LABELS
        errors.add(:base, I18n.t("boards.errors.too_many_labels", count: MAX_LABELS))
      end

      ids = label_tag_ids
      errors.add(:base, I18n.t("boards.errors.duplicate_label_tag")) if ids.uniq.size != ids.size

      missing = ids.uniq - Tag.where(id: ids).pluck(:id)
      if missing.any?
        errors.add(:base, I18n.t("boards.errors.unknown_tag_ids", tag_ids: missing.join(",")))
      end

      if labels.any? { |label| !label["color"].match?(LABEL_COLOR_FORMAT) }
        errors.add(:base, I18n.t("boards.errors.invalid_label_color"))
      end

      if labels.any? { |label| label["text"].to_s.length > MAX_LABEL_TEXT_LENGTH }
        errors.add(:base, I18n.t("boards.errors.label_text_too_long", count: MAX_LABEL_TEXT_LENGTH))
      end
    end
  end
end

# == Schema Information
#
# Table name: discourse_kanban_boards
#
#  id                   :bigint           not null, primary key
#  archived             :boolean          default(FALSE), not null
#  archived_at          :datetime
#  card_style           :integer          default(0), not null
#  category_ids         :integer          default([]), not null, is an Array
#  description_cooked   :text
#  description_raw      :text
#  labels               :jsonb            default([]), not null
#  name                 :string           not null
#  original_slug        :string
#  require_confirmation :boolean          default(TRUE), not null
#  show_tags            :boolean          default(FALSE), not null
#  show_topic_thumbnail :boolean          default(FALSE), not null
#  slug                 :string           not null
#  tag_ids              :integer          default([]), not null, is an Array
#  created_at           :datetime         not null
#  updated_at           :datetime         not null
#  archived_by_id       :bigint
#  created_by_id        :bigint
#  updated_by_id        :bigint
#
# Indexes
#
#  idx_kanban_boards_category_ids                  (category_ids) USING gin
#  idx_kanban_boards_tag_ids                       (tag_ids) USING gin
#  index_discourse_kanban_boards_on_created_by_id  (created_by_id)
#  index_discourse_kanban_boards_on_slug           (slug) UNIQUE
#
