# frozen_string_literal: true

module Chat
  class CategoryChannel < Channel
    alias_method :category, :chatable

    delegate :read_restricted?, to: :category
    delegate :url, to: :chatable, prefix: true

    %i[category_channel? public_channel? chatable_has_custom_fields?].each do |name|
      define_method(name) { true }
    end

    STAFF_GROUP_IDS = Group::AUTO_GROUPS.values_at(:admins, :moderators, :staff)

    def allowed_group_ids
      return if !read_restricted?

      STAFF_GROUP_IDS |
        category
          .category_groups
          .where(
            permission_type: [
              CategoryGroup.permission_types[:full],
              CategoryGroup.permission_types[:create_post],
            ],
          )
          .pluck(:group_id)
    end

    def title(_ = nil)
      name.presence || category.name
    end

    def generate_auto_slug
      return if slug.present?
      self.slug = Slug.for(title.strip, "", SLUG_MAX_LENGTH)
      self.slug = "" if slug.length > SLUG_MAX_LENGTH || duplicate_slug?
    end

    def hashtag_audience
      return HashtagAudience.public_audience if category.nil?

      if !category.read_restricted? && Chat.anonymous_public_channel_access_allowed? &&
           !SiteSetting.login_required?
        return HashtagAudience.anonymous
      end

      posting_permissions =
        Category::POST_CREATION_PERMISSIONS.map { |p| CategoryGroup.permission_types[p] }
      category_group_ids =
        if category.category_groups.exists?
          category
            .category_groups
            .where(permission_type: posting_permissions)
            .distinct
            .pluck(:group_id)
        elsif !category.read_restricted?
          [Group::AUTO_GROUPS[:everyone]]
        else
          []
        end
      category_group_ids = [Group::AUTO_GROUPS[:admins]] if category_group_ids.empty?

      chat_group_ids = Chat.allowed_group_ids - [Group::AUTO_GROUPS[:anonymous_users]]
      return HashtagAudience.public_audience if chat_group_ids.empty?

      suppress_admin = SiteSetting.suppress_secured_categories_from_admin
      sets =
        category_group_ids.flat_map do |category_group_id|
          chat_group_ids.filter_map do |chat_group_id|
            if !suppress_admin &&
                 (
                   category_group_id == Group::AUTO_GROUPS[:admins] ||
                     chat_group_id == Group::AUTO_GROUPS[:admins]
                 )
              next
            end

            category_expanded = HashtagAudience.expand_group(category_group_id)
            chat_expanded = HashtagAudience.expand_group(chat_group_id)
            next if category_expanded.nil? || chat_expanded.nil?

            category_expanded | chat_expanded
          end
        end

      HashtagAudience.from_group_sets(sets)
    end
  end
end

# == Schema Information
#
# Table name: chat_channels
#
#  id                          :bigint           not null, primary key
#  allow_channel_wide_mentions :boolean          default(TRUE), not null
#  auto_join_users             :boolean          default(FALSE), not null
#  chatable_type               :string           not null
#  delete_after_seconds        :integer
#  deleted_at                  :datetime
#  description                 :text
#  emoji                       :string
#  messages_count              :integer          default(0), not null
#  name                        :string
#  slug                        :string
#  status                      :integer          default("open"), not null
#  threading_enabled           :boolean          default(FALSE), not null
#  type                        :string
#  user_count                  :integer          default(0), not null
#  user_count_stale            :boolean          default(FALSE), not null
#  created_at                  :datetime         not null
#  updated_at                  :datetime         not null
#  chatable_id                 :bigint           not null
#  deleted_by_id               :integer
#  featured_in_category_id     :integer
#  last_message_id             :bigint
#
# Indexes
#
#  index_chat_channels_on_chatable_id                    (chatable_id)
#  index_chat_channels_on_chatable_id_and_chatable_type  (chatable_id,chatable_type)
#  index_chat_channels_on_last_message_id                (last_message_id)
#  index_chat_channels_on_messages_count                 (messages_count)
#  index_chat_channels_on_slug                           (slug) UNIQUE WHERE ((slug)::text <> ''::text)
#  index_chat_channels_on_status                         (status)
#
