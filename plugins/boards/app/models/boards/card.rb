# frozen_string_literal: true

module Boards
  class Card < ActiveRecord::Base
    self.table_name = "discourse_kanban_cards"

    belongs_to :board, class_name: "Boards::Board", inverse_of: :cards
    belongs_to :column, class_name: "Boards::Column", inverse_of: :cards, optional: true
    belongs_to :topic, -> { with_deleted }, optional: true
    belongs_to :created_by, class_name: "User", optional: true
    belongs_to :updated_by, class_name: "User", optional: true
    belongs_to :notes_author, class_name: "User", optional: true
    belongs_to :assigned_to, polymorphic: true, optional: true
    has_many :attachment_references, -> { order(:id) }, as: :target, class_name: "UploadReference"
    has_many :attachments, through: :attachment_references, source: :upload

    attr_accessor :notes_editor_id

    self.ignored_columns = %w[membership_mode labels]

    RECENCY_WINDOW = 1.week
    MAX_NOTES_LENGTH = 32_000
    BAKED_VERSION = 1

    enum :card_type, { floater: 0, topic: 1 }, default: :floater

    validates :position, presence: true
    validates :notes, length: { maximum: MAX_NOTES_LENGTH }, if: :will_save_change_to_notes?
    validates :column_id, presence: true

    validate :validate_type_integrity

    before_validation :normalize_card_type
    before_validation :initialize_column_changed_at, on: :create
    before_save :save_notes_author, :cook_notes, if: :will_save_change_to_notes?
    before_create :set_updated_by_id
    after_destroy :clear_attachments!, if: :floater?

    scope :with_column, -> { where.not(column_id: nil) }
    scope :ordered, -> { order(:position, :id) }
    scope :topic_visible_to,
          ->(guardian) do
            where(card_type: :topic).where(
              Topic
                .listable_topics
                .secured(guardian)
                .where("topics.id = discourse_kanban_cards.topic_id")
                .where.not(id: Category.where.not(topic_id: nil).select(:topic_id))
                .arel
                .exists,
            )
          end

    class << self
      def destroy_with_attachments!(cards)
        transaction do
          cards.floater.find_each(&:destroy!)
          cards.topic.delete_all
        end
      end

      def outside_constraints(category_ids:, tag_ids:)
        return none if category_ids.blank? && tag_ids.blank?

        where(card_type: :topic).where.not(
          topics_matching(category_ids:, tag_ids:)
            .where("topics.id = discourse_kanban_cards.topic_id")
            .arel
            .exists,
        )
      end

      def normalize_tag_ids!(values)
        normalized_tag_ids = normalize_tag_id_values!(values)

        unknown_tag_ids = tag_ids_missing_from_database(normalized_tag_ids)
        return normalized_tag_ids if unknown_tag_ids.empty?

        raise Discourse::InvalidParameters.new(
                I18n.t("boards.errors.unknown_tag_ids", tag_ids: unknown_tag_ids.join(",")),
              )
      end

      def normalize_visible_tag_ids!(values, guardian)
        normalized_tag_ids = normalize_tag_ids!(values)
        return normalized_tag_ids if normalized_tag_ids.blank? || guardian&.is_admin?

        visible_tag_ids =
          DiscourseTagging.visible_tags(guardian).where(id: normalized_tag_ids).pluck(:id)
        hidden_tag_ids = normalized_tag_ids - visible_tag_ids
        return normalized_tag_ids if hidden_tag_ids.empty?

        raise Discourse::InvalidParameters.new(
                I18n.t("boards.errors.unknown_tag_ids", tag_ids: hidden_tag_ids.join(",")),
              )
      end

      def ordered_tags(tag_ids)
        normalized_tag_ids = normalize_tag_id_values!(tag_ids)
        return [] if normalized_tag_ids.blank?

        tags_by_id = Tag.where(id: normalized_tag_ids).index_by(&:id)
        normalized_tag_ids.filter_map { |tag_id| tags_by_id[tag_id] }
      end

      def preload_tags(cards)
        cards = Array(cards)
        return cards if cards.empty?

        all_tag_ids = cards.flat_map(&:tag_ids).uniq
        tags_by_id = all_tag_ids.empty? ? {} : Tag.where(id: all_tag_ids).index_by(&:id)

        cards.each do |card|
          sorted = card.tag_ids.filter_map { |id| tags_by_id[id] }.sort_by { |t| t.name.to_s }
          card.instance_variable_set(:@tags, sorted)
        end

        cards
      end

      private

      def topics_matching(category_ids:, tag_ids:)
        constraints = {
          category_id: category_ids.presence,
          id: tag_ids.presence && TopicTag.where(tag_id: tag_ids).select(:topic_id),
        }

        Topic.with_deleted.where(constraints.compact)
      end

      def tag_ids_missing_from_database(tag_ids)
        return [] if tag_ids.blank?

        existing_tag_ids = Tag.where(id: tag_ids).pluck(:id)
        tag_ids - existing_tag_ids
      end

      def normalize_tag_id_values!(values)
        raw_values = Array(values)
        raw_values.compact_blank.map { |value| Integer(value) }.reject(&:zero?).uniq
      rescue ArgumentError, TypeError
        raise Discourse::InvalidParameters.new(
                I18n.t("boards.errors.unknown_tag_ids", tag_ids: raw_values.join(",")),
              )
      end
    end

    def url
      "#{Discourse.base_url}/boards/#{board.slug}/#{board.id}/cards/#{id}"
    end

    def relative_url
      "#{Discourse.base_path}/boards/api/boards/#{board_id}/cards/#{id}"
    end

    def tags
      @tags ||= Tag.where(id: tag_ids).order(:name).to_a
    end

    def recency_at
      @recency_at ||= [column_changed_at, topic? ? topic&.bumped_at : updated_at].compact.max
    end

    def recent_for_column?
      recency_at.present? && recency_at >= RECENCY_WINDOW.ago
    end

    def resolved_title
      return title if topic_id.blank?
      topic&.title
    end

    def unicode_title
      Emoji.gsub_emoji_to_unicode(resolved_title)
    end

    def cook_notes
      cooked_notes_will_change!
      self.cooked_notes = notes.present? ? PrettyText.cook(notes) : nil
      self.baked_version = BAKED_VERSION
    end

    def notes_preview_allowed?
      notes_author.present? && !notes_author.silenced?
    end

    def notes_digest
      Digest::SHA256.hexdigest(notes.to_s)
    end

    def enqueue_notes_processing(editor_id)
      Jobs.enqueue(Jobs::Boards::ProcessCardNotes, card_id: id, user_id: editor_id, notes_digest:)
    end

    def clear_attachments!
      UploadReference.where(target: self).delete_all
    end

    def update_attachments!(user:, add: nil, remove: nil)
      return if add.blank? && remove.blank?

      add_ids = normalize_attachment_ids(add)
      remove_ids = normalize_attachment_ids(remove)
      with_lock do
        unless floater?
          raise Discourse::InvalidParameters.new(
                  I18n.t("boards.errors.attachments_require_floater"),
                )
        end

        new_ids = add_ids - attachment_references.pluck(:upload_id)
        uploads =
          Upload.where(id: new_ids).where(id: UserUpload.where(user:).select(:upload_id)).to_a

        if uploads.length != new_ids.length ||
             uploads.any? { |upload|
               upload.url.blank? || (upload.secure? && upload.access_control_post_id?)
             }
          raise Discourse::InvalidParameters.new(I18n.t("boards.errors.invalid_card_attachments"))
        end

        attachment_references.where(upload_id: remove_ids - add_ids).delete_all
        new_ids.each { |upload_id| attachment_references.create!(upload_id:) }
      end
    end

    private

    def normalize_attachment_ids(values)
      Array(values).compact_blank.map { |value| Integer(value.to_s, 10) }.uniq
    rescue ArgumentError
      raise Discourse::InvalidParameters.new(I18n.t("boards.errors.invalid_card_attachments"))
    end

    def save_notes_author
      notes_author_id_will_change!
      self.notes_author_id = notes.present? ? notes_editor_id : nil
      self.notes_editor_id = nil
    end

    def set_updated_by_id
      self.updated_by_id = created_by_id
    end

    def initialize_column_changed_at
      return if column_changed_at.present? || column_id.blank?

      self.column_changed_at = updated_at || created_at || Time.zone.now
    end

    def normalize_card_type
      return if topic_id.blank?

      self.card_type = :topic
    end

    def validate_type_integrity
      if topic?
        errors.add(:topic_id, :blank) if topic_id.blank?
      else
        errors.add(:title, :blank) if title.blank?
        errors.add(:topic_id, :present) if topic_id.present?
      end
    end
  end
end

# == Schema Information
#
# Table name: discourse_kanban_cards
#
#  id                 :bigint           not null, primary key
#  assigned_to_type   :string
#  baked_version      :integer
#  card_type          :integer          default(0), not null
#  column_changed_at  :datetime         not null
#  cooked_notes       :text
#  due_at             :datetime
#  inline_onebox_data :jsonb
#  notes              :text
#  position           :bigint           default(0), not null
#  tag_ids            :integer          default([]), not null, is an Array
#  title              :string
#  created_at         :datetime         not null
#  updated_at         :datetime         not null
#  assigned_to_id     :bigint
#  board_id           :bigint           not null
#  column_id          :bigint
#  created_by_id      :bigint
#  notes_author_id    :integer
#  topic_id           :bigint
#  updated_by_id      :bigint
#
# Indexes
#
#  idx_kanban_cards_assigned_to              (assigned_to_type,assigned_to_id)
#  idx_kanban_cards_board_column_position    (board_id,column_id,position)
#  idx_kanban_cards_board_id                 (board_id)
#  idx_kanban_cards_column_id                (column_id)
#  idx_kanban_cards_topic_id                 (topic_id)
#  idx_kanban_cards_unique_topic_per_column  (board_id,column_id,topic_id) UNIQUE WHERE ((topic_id IS NOT NULL) AND (column_id IS NOT NULL))
#
# Foreign Keys
#
#  fk_rails_...  (board_id => discourse_kanban_boards.id) ON DELETE => cascade
#  fk_rails_...  (column_id => discourse_kanban_columns.id) ON DELETE => nullify
#  fk_rails_...  (topic_id => topics.id) ON DELETE => cascade
#
