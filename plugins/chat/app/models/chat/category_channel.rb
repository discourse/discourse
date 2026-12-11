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

      group_ids =
        category
          .category_groups
          .where(
            permission_type: [
              CategoryGroup.permission_types[:full],
              CategoryGroup.permission_types[:create_post],
            ],
          )
          .pluck(:group_id)

      if !SiteSetting.suppress_secured_categories_from_admin
        group_ids |= [Group::AUTO_GROUPS[:admins]]
      end
      group_ids
    end

    def message_bus_group_ids
      return if !read_restricted?

      audiences =
        allowed_group_ids.map do |group_id|
          Chat.restricted_category_message_bus_audience_id(group_id)
        end
      if category.read_restricted? && !SiteSetting.suppress_secured_categories_from_admin
        admins_group_id = Group::AUTO_GROUPS[:admins]
        explicit_admin_grant =
          category.category_groups.exists?(
            group_id: admins_group_id,
            permission_type: CategoryGroup.permission_types.values_at(:full, :create_post),
          )
        if !explicit_admin_grant
          audiences.delete(Chat.restricted_category_message_bus_audience_id(admins_group_id))
        end
        audiences << Chat::RESTRICTED_CATEGORY_ADMIN_AUDIENCE
      end
      if SiteSetting.suppress_secured_categories_from_admin
        audiences +=
          category
            .category_groups
            .where(permission_type: CategoryGroup.permission_types[:readonly])
            .pluck(:group_id)
            .map do |group_id|
              Chat.restricted_category_message_bus_audience_id(group_id, readonly_admin: true)
            end
      end
      audiences
    end

    def message_bus_user_ids
      nil
    end

    def allowed_user_ids
      return if !read_restricted? || !SiteSetting.suppress_secured_categories_from_admin

      User
        .where(admin: true)
        .filter_map { |user| user.id if user.guardian.can_join_chat_channel?(self) }
    end

    def title(_ = nil)
      name.presence || category.name
    end

    def generate_auto_slug
      return if slug.present?
      self.slug = Slug.for(title.strip, "", SLUG_MAX_LENGTH)
      self.slug = "" if slug.length > SLUG_MAX_LENGTH || duplicate_slug?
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
