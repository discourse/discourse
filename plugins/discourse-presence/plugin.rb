# frozen_string_literal: true

# name: discourse-presence
# about: Show which users are replying to a topic, or editing a post
# version: 2.0
# authors: André Pereira, David Taylor, tgxworld
# url: https://github.com/discourse/discourse/tree/main/plugins/discourse-presence

enabled_site_setting :presence_enabled

register_asset "stylesheets/presence.scss"

after_initialize do
  register_presence_channel_prefix("discourse-presence") do |channel_name|
    admins_group_id = ::Group::AUTO_GROUPS[:admins]
    moderators_group_id = ::Group::AUTO_GROUPS[:moderators]
    implicit_group_ids = ::Group::AUTO_GROUPS.values_at(:everyone, :logged_in_users)
    moderator_covering_group_ids =
      implicit_group_ids + [moderators_group_id, ::Group::AUTO_GROUPS[:staff]]

    topic_secure_group_ids = ->(topic) { topic.category ? topic.secure_group_ids : [] }

    intersect_with_category = ->(group_ids, secure_group_ids) do
      if secure_group_ids && (secure_group_ids & implicit_group_ids).blank?
        group_ids & secure_group_ids
      else
        group_ids
      end
    end

    add_moderator_access = ->(config, topic) do
      if topic.private_message?
        if topic.is_official_warning? || topic.has_flags? ||
             topic.topic_allowed_groups.exists?(
               group_id: [moderators_group_id, ::Group::AUTO_GROUPS[:staff]],
             )
          config.allowed_group_ids |= [moderators_group_id]
        else
          moderator_ids = topic.all_allowed_users.moderators.human_users.pluck(:id)
          if moderator_ids.present?
            config.allowed_user_ids ||= []
            config.allowed_user_ids |= moderator_ids
          end
        end
      elsif secure_group_ids = topic_secure_group_ids.call(topic)
        if (secure_group_ids & moderator_covering_group_ids).present?
          config.allowed_group_ids |= [moderators_group_id]
        elsif secure_group_ids.present?
          moderator_ids =
            User
              .moderators
              .human_users
              .where(id: GroupUser.where(group_id: secure_group_ids).select(:user_id))
              .pluck(:id)
          if moderator_ids.present?
            config.allowed_user_ids ||= []
            config.allowed_user_ids |= moderator_ids
          end
        end
      else
        config.allowed_group_ids |= [moderators_group_id]
      end

      config
    end

    restrict_to_shared_draft = ->(config, topic) do
      next config if topic.private_message? || !topic.shared_draft?

      shared_draft_group_ids = SiteSetting.shared_drafts_allowed_groups_map
      next config if (shared_draft_group_ids & implicit_group_ids).present?

      allowed_group_ids = config.allowed_group_ids.to_a
      allowed_user_ids = config.allowed_user_ids.to_a

      allowed_group_ids.delete(admins_group_id)

      covered_shared_draft_group_ids = shared_draft_group_ids.dup
      if shared_draft_group_ids.include?(::Group::AUTO_GROUPS[:staff])
        covered_shared_draft_group_ids << moderators_group_id
      elsif shared_draft_group_ids.include?(admins_group_id) &&
            shared_draft_group_ids.include?(moderators_group_id)
        covered_shared_draft_group_ids << ::Group::AUTO_GROUPS[:staff]
      end

      broad_group_ids = implicit_group_ids + [::Group::AUTO_GROUPS[:trust_level_0]]
      retained_group_ids = allowed_group_ids & covered_shared_draft_group_ids
      retained_group_ids |= shared_draft_group_ids if (allowed_group_ids & broad_group_ids).present?
      cross_group_ids = allowed_group_ids - covered_shared_draft_group_ids - broad_group_ids

      if allowed_user_ids.present?
        allowed_user_ids =
          GroupUser
            .where(group_id: shared_draft_group_ids, user_id: allowed_user_ids)
            .distinct
            .pluck(:user_id)
      end

      if cross_group_ids.present?
        allowed_user_ids |=
          GroupUser
            .where(group_id: shared_draft_group_ids)
            .where(user_id: GroupUser.where(group_id: cross_group_ids).select(:user_id))
            .distinct
            .pluck(:user_id)
      end

      retained_group_ids << admins_group_id
      config.allowed_group_ids = retained_group_ids.uniq.presence
      config.allowed_user_ids = allowed_user_ids.uniq.presence
      config
    end

    if topic_id = channel_name[%r{/discourse-presence/reply/(\d+)}, 1]
      topic = Topic.find(topic_id)
      config = PresenceChannel::Config.new

      if topic.private_message?
        config.allowed_user_ids = topic.allowed_users.pluck(:id)
        config.allowed_group_ids = topic.allowed_groups.pluck(:group_id) + [admins_group_id]
        if topic.is_official_warning? || topic.has_flags?
          config.allowed_group_ids |= [moderators_group_id]
        end
      elsif secure_group_ids = topic_secure_group_ids.call(topic)
        config.allowed_group_ids = secure_group_ids + [admins_group_id]
      else
        # config.public=true would make data available to anon, so use the tl0 group instead
        config.allowed_group_ids = [::Group::AUTO_GROUPS[:trust_level_0]]
      end

      restrict_to_shared_draft.call(config, topic)
    elsif topic_id = channel_name[%r{/discourse-presence/whisper/(\d+)}, 1]
      topic = Topic.find(topic_id)
      whisper_allowed_group_ids = SiteSetting.whispers_allowed_groups_map

      if !topic.private_message? && topic.shared_draft?
        shared_draft_group_ids = SiteSetting.shared_drafts_allowed_groups_map
        required_group_ids = [whisper_allowed_group_ids]
        if (
             shared_draft_group_ids &
               [::Group::AUTO_GROUPS[:everyone], ::Group::AUTO_GROUPS[:logged_in_users]]
           ).blank?
          required_group_ids << shared_draft_group_ids
        end
        secure_group_ids = topic_secure_group_ids.call(topic)
        if secure_group_ids && (secure_group_ids & implicit_group_ids).blank?
          required_group_ids << secure_group_ids
        end
        shared_group_ids = required_group_ids.reduce(:&)
        allowed_users = GroupUser.where(group_id: required_group_ids.first)

        required_group_ids
          .drop(1)
          .each do |group_ids|
            allowed_users =
              allowed_users.where(user_id: GroupUser.where(group_id: group_ids).select(:user_id))
          end

        if shared_group_ids.present?
          allowed_users =
            allowed_users.where.not(
              user_id: GroupUser.where(group_id: shared_group_ids).select(:user_id),
            )
        end

        allowed_user_ids = allowed_users.distinct.pluck(:user_id)

        # Admins bypass shared-draft visibility unless secured categories are suppressed.
        if !SiteSetting.suppress_secured_categories_from_admin &&
             !whisper_allowed_group_ids.include?(::Group::AUTO_GROUPS[:admins])
          allowed_user_ids.concat(
            GroupUser
              .where(group_id: whisper_allowed_group_ids)
              .where(
                user_id: GroupUser.where(group_id: ::Group::AUTO_GROUPS[:admins]).select(:user_id),
              )
              .distinct
              .pluck(:user_id),
          )
        else
          if !SiteSetting.suppress_secured_categories_from_admin
            shared_group_ids << ::Group::AUTO_GROUPS[:admins]
          end
        end

        next(
          PresenceChannel::Config.new(
            allowed_user_ids: allowed_user_ids.uniq.presence,
            allowed_group_ids: shared_group_ids.uniq.presence,
          )
        )
      end

      if topic.private_message?
        topic_allowed_group_ids = topic.allowed_groups.pluck(:id)
        topic_allowed_user_ids = topic.all_allowed_users.pluck(:id)
      elsif secure_group_ids = topic_secure_group_ids.call(topic)
        if (secure_group_ids & implicit_group_ids).present?
          next PresenceChannel::Config.new(allowed_group_ids: whisper_allowed_group_ids)
        end
        topic_allowed_group_ids = secure_group_ids.dup
        topic_allowed_user_ids = []
      else
        next PresenceChannel::Config.new(allowed_group_ids: whisper_allowed_group_ids)
      end

      if !SiteSetting.suppress_secured_categories_from_admin
        topic_allowed_group_ids << ::Group::AUTO_GROUPS[:admins]
      end

      shared_group_ids = whisper_allowed_group_ids & topic_allowed_group_ids
      whisper_only_group_ids = whisper_allowed_group_ids - shared_group_ids
      topic_only_group_ids = topic_allowed_group_ids - shared_group_ids

      allowed_user_ids =
        if topic.private_message? && whisper_only_group_ids.present?
          topic_allowed_user_ids &
            GroupUser.where(group_id: whisper_only_group_ids).distinct.pluck(:user_id)
        else
          []
        end

      # Presence configs combine groups with OR, so only cross-group members need user entries.
      if whisper_only_group_ids.present? && topic_only_group_ids.present?
        allowed_user_ids.concat(
          GroupUser
            .where(group_id: whisper_only_group_ids)
            .where(user_id: GroupUser.where(group_id: topic_only_group_ids).select(:user_id))
            .distinct
            .pluck(:user_id),
        )
      end

      PresenceChannel::Config.new(
        allowed_user_ids: allowed_user_ids.uniq.presence,
        allowed_group_ids: shared_group_ids.presence,
      )
    elsif post_id = channel_name[%r{/discourse-presence/edit/(\d+)}, 1]
      post = Post.find(post_id)
      topic = Topic.find(post.topic_id)
      secure_group_ids = topic_secure_group_ids.call(topic) unless topic.private_message?

      config = PresenceChannel::Config.new(allowed_group_ids: [admins_group_id])

      # Locked posts are staff only
      if post.locked?
        add_moderator_access.call(config, topic)
        next restrict_to_shared_draft.call(config, topic)
      end

      # Whispers posts are for allowed whisper groups
      if post.whisper?
        if topic.private_message?
          config.allowed_user_ids = topic.allowed_users.pluck(:id)
          config.allowed_group_ids |= topic.allowed_groups.pluck(:group_id)
          if topic.is_official_warning? || topic.has_flags?
            whisper_allowed_group_ids = SiteSetting.whispers_allowed_groups_map
            if (whisper_allowed_group_ids & moderator_covering_group_ids).present?
              config.allowed_group_ids |= [moderators_group_id]
            elsif whisper_allowed_group_ids.present?
              config.allowed_user_ids |=
                User
                  .moderators
                  .human_users
                  .where(id: GroupUser.where(group_id: whisper_allowed_group_ids).select(:user_id))
                  .pluck(:id)
            end
          end
        else
          add_moderator_access.call(config, topic)
          whisper_allowed_group_ids =
            intersect_with_category.call(SiteSetting.whispers_allowed_groups_map, secure_group_ids)
          config.allowed_group_ids |= whisper_allowed_group_ids
        end
        next restrict_to_shared_draft.call(config, topic)
      end

      if post.user&.guardian&.can_see?(topic)
        config.allowed_user_ids ||= []
        config.allowed_user_ids |= [post.user_id]
      end

      if topic.private_message? && post.wiki
        # Ignore trust level and just publish to all allowed groups since
        # trying to figure out which users in the allowed groups have
        # the necessary trust levels can lead to a large array of user ids
        # if the groups are big.
        config.allowed_user_ids ||= []
        config.allowed_user_ids |= topic.allowed_users.pluck(:id)
        config.allowed_group_ids |= topic.allowed_groups.pluck(:id)
        if topic.is_official_warning? || topic.has_flags?
          config.allowed_group_ids |= [moderators_group_id]
        end
      else
        add_moderator_access.call(config, topic)

        if post.wiki
          wiki_post_allowed_group_ids =
            intersect_with_category.call(
              SiteSetting.edit_wiki_post_allowed_groups_map,
              secure_group_ids,
            )
          config.allowed_group_ids |= wiki_post_allowed_group_ids
        end
      end

      if !topic.private_message? && SiteSetting.edit_all_post_groups_map.present?
        edit_all_post_group_ids =
          intersect_with_category.call(SiteSetting.edit_all_post_groups_map, secure_group_ids)
        config.allowed_group_ids |= edit_all_post_group_ids
      end

      if SiteSetting.enable_category_group_moderation? && topic.category
        category_moderating_group_ids =
          intersect_with_category.call(
            topic.category.moderating_groups.pluck(:id),
            secure_group_ids,
          )
        config.allowed_group_ids |= category_moderating_group_ids
      end

      restrict_to_shared_draft.call(config, topic)
    elsif post_id = channel_name[%r{/discourse-presence/translate/(\d+)}, 1]
      post = Post.find(post_id)
      topic = Topic.find(post.topic_id)

      config =
        PresenceChannel::Config.new(allowed_group_ids: [admins_group_id], allowed_user_ids: [])

      if topic.private_message?
        config.allowed_user_ids |= topic.allowed_users.pluck(:id)
        config.allowed_group_ids |= topic.allowed_groups.pluck(:group_id)
        if topic.is_official_warning? || topic.has_flags?
          config.allowed_group_ids |= [moderators_group_id]
        end
      elsif secure_group_ids = topic_secure_group_ids.call(topic)
        config.allowed_group_ids |= secure_group_ids
      else
        config.allowed_group_ids |= [moderators_group_id]
        if SiteSetting.content_localization_enabled
          config.allowed_group_ids |= SiteSetting.content_localization_allowed_groups_map
        end
      end

      if SiteSetting.content_localization_allow_author_localization &&
           post.user&.guardian&.can_see?(topic)
        config.allowed_user_ids |= [post.user_id]
      end

      restrict_to_shared_draft.call(config, topic)
    end
  rescue ActiveRecord::RecordNotFound
    nil
  end
end
