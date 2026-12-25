# frozen_string_literal: true

module Chat
  module GuardianExtensions
    def can_moderate_chat?(chatable)
      case chatable.class.name
      when "Category"
        is_staff? || is_category_group_moderator?(chatable)
      else
        is_staff?
      end
    end

    def can_chat?
      return false if anonymous?
      return true if @user.bot?

      if @user.anonymous?
        SiteSetting.allow_chat_in_anonymous_mode &&
          AnonymousShadowCreator.get_master(@user)&.guardian&.can_chat?
      else
        @user.in_any_groups?(Chat.allowed_group_ids)
      end
    end

    def can_direct_message?
      @user.in_any_groups?(SiteSetting.direct_message_enabled_groups_map)
    end

    def can_create_chat_message?
      return false if anonymous?

      !SpamRule::AutoSilence.prevent_posting?(@user)
    end

    def can_create_direct_message?
      is_staff? || can_direct_message?
    end

    def can_send_direct_message?(channel)
      return true if is_staff? || @user.bot?

      can_chat? && channel.chatable.user_can_access?(@user) && !@user.suspended?
    end

    def allowing_direct_messages?
      @user.user_option.allow_private_messages
    end

    def recipient_can_chat?(target)
      target.guardian.can_chat? && target.user_option.chat_enabled
    end

    def recipient_not_muted?(target)
      !is_muting_user?(target)
    end

    def recipient_not_ignored?(target)
      !is_ignoring_user?(target)
    end

    def recipient_allows_direct_messages?(target)
      return true if is_staff?
      return false if !target.user_option.allow_private_messages

      user_comm_screener = UserCommScreener.new(acting_user: @user, target_user_ids: target.id)

      !user_comm_screener.disallowing_pms_from_actor?(target.id) && !target.suspended?
    end

    def hidden_tag_names
      @hidden_tag_names ||= DiscourseTagging.hidden_tag_names(self)
    end

    # Staff keep global authority. A scoped manager of a private space may
    # also create and delete the channels of that category, but never DMs.
    def can_create_chat_channel?(category = nil)
      is_staff? || can_manage_category_private_space?(category)
    end

    # UI hint for the channel list menu. It mirrors the controller and service
    # create policies and is only offered to delegated (non-staff) actors.
    # Managing a category is enough; no separate posting permission is required.
    def can_create_delegated_chat_channel?(category)
      category.present? && delegated_chat_channel_category_ids.include?(category.id)
    end

    def delegated_chat_channel_category_ids
      return [] if is_staff? || !SiteSetting.chat_enabled || !SiteSetting.enable_public_channels
      return [] if !can_chat?

      category_private_space_manage_ids
    end

    def can_delete_chat_channel?(channel = nil)
      is_staff? || can_manage_category_channel?(channel)
    end

    def can_manage_category_channel?(channel)
      !!channel&.category_channel? && can_manage_category_private_space?(channel.chatable)
    end

    # Channel status intentionally has no bearing on whether the channel
    # name and description can be edited.
    def can_edit_chat_channel?(channel)
      if channel.direct_message_channel?
        is_staff? || channel.chatable.user_can_access?(@user)
      elsif channel.category_channel?
        is_staff? || can_manage_category_channel?(channel)
      end
    end

    # The only part of the thread that can be changed is the title
    # so this isn't too dangerous, if we end up wanting to change
    # more things in future we may want to re-evaluate to be staff-only here.
    def can_edit_thread?(thread)
      return false if !can_post_in_chatable?(thread.channel.chatable)
      return false if !can_modify_channel_message?(thread.channel)

      is_staff? || thread.original_message_user_id == @user.id
    end

    def can_move_chat_messages?(channel)
      can_moderate_chat?(channel.chatable)
    end

    def can_create_channel_message?(chat_channel)
      valid_statuses = can_use_closed_channel?(chat_channel) ? %w[open closed] : ["open"]
      valid_statuses.include?(chat_channel.status)
    end

    # This is intentionally identical to can_create_channel_message, we
    # may want to have different conditions here in future.
    def can_modify_channel_message?(chat_channel)
      return chat_channel.open? || chat_channel.closed? if can_use_closed_channel?(chat_channel)
      chat_channel.open?
    end

    # Staff, and scoped managers within their own category channels, keep
    # participating while a channel is closed. Read-only and archived stay frozen.
    def can_use_closed_channel?(chat_channel)
      is_staff? || can_manage_category_channel?(chat_channel)
    end

    def can_change_channel_status?(chat_channel, target_status)
      return false if chat_channel.status.to_sym == target_status.to_sym
      return false if !is_staff?

      # FIXME: This logic shouldn't be handled in guardian
      case target_status
      when :closed
        chat_channel.open?
      when :open
        chat_channel.closed?
      when :archived
        chat_channel.read_only?
      when :read_only
        chat_channel.closed? || chat_channel.open?
      else
        false
      end
    end

    def can_rebake_chat_message?(message)
      return false if !can_modify_channel_message?(message.chat_channel)
      is_staff? || @user.has_trust_level?(TrustLevel[4])
    end

    def can_see_chatable?(chatable)
      case chatable
      when Category
        can_see_category?(chatable)
      when Chat::DirectMessage
        chatable.user_can_access?(@user)
      else
        true
      end
    end

    def can_preview_chat_channel?(chat_channel)
      return false if !chat_channel&.chatable

      can_see_chatable?(chat_channel.chatable)
    end

    def can_preview_anonymous_public_chat_channel?(chat_channel)
      return false if !Chat.anonymous_public_channel_access_allowed?
      return false if !chat_channel&.category_channel?

      Guardian.new(nil).can_preview_chat_channel?(chat_channel)
    end

    def can_see_chat_message?(message)
      return false if !can_preview_chat_channel?(message.chat_channel)
      return true if !message.trashed?

      message.user_id == @user.id || is_staff?
    end

    def can_see_chat_thread?(thread)
      # Replies in a channel without threading are ordinary timeline messages,
      # so the thread's original message does not gate them.
      return true if !thread.effective?
      return false if thread.original_message.blank?
      return true if !thread.original_message.trashed?

      can_moderate_chat?(thread.channel.chatable)
    end

    def can_join_chat_channel?(chat_channel, post_allowed_category_ids: nil)
      return false if anonymous?
      return false unless can_chat?
      can_preview_chat_channel?(chat_channel) &&
        can_post_in_chatable?(
          chat_channel.chatable,
          post_allowed_category_ids: post_allowed_category_ids,
        )
    end

    # Joining without the participation scoped managers get from managing the
    # category. Guards actions that cross the channel boundary, like inviting.
    def can_natively_join_chat_channel?(chat_channel)
      return false if anonymous? || !can_chat?
      return can_join_chat_channel?(chat_channel) if !chat_channel.category_channel?

      can_preview_chat_channel?(chat_channel) &&
        can_natively_post_in_category?(chat_channel.chatable)
    end

    def can_post_in_chatable?(chatable, post_allowed_category_ids: nil)
      case chatable
      when Category
        # technically when fetching channels in channel_fetcher we alread scope it to
        # categories with post_create_allowed(guardian) so this is redundant but still
        # valuable to have here when we're not fetching channels through channel_fetcher
        if post_allowed_category_ids
          return false unless chatable
          return false if is_anonymous?
          return true if is_admin?
          post_allowed_category_ids.include?(chatable.id)
        else
          if is_anonymous?
            SiteSetting.allow_chat_in_anonymous_mode &&
              AnonymousShadowCreator.get_master(@user)&.guardian&.can_post_in_category?(chatable)
          else
            can_post_in_category?(chatable)
          end
        end
      when Chat::DirectMessage
        true
      end
    end

    def can_flag_chat_messages?
      return false if @user.silenced?
      @user.in_any_groups?(SiteSetting.chat_message_flag_allowed_groups_map)
    end

    # Illegal content must be reportable by anyone, regardless of flagging permissions.
    def can_only_flag_chat_messages_as_illegal?
      SiteSetting.allow_all_users_to_flag_illegal_content && !can_flag_chat_messages?
    end

    def can_flag_in_chat_channel?(chat_channel, post_allowed_category_ids: nil)
      return false if !can_modify_channel_message?(chat_channel)

      can_join_chat_channel?(chat_channel, post_allowed_category_ids: post_allowed_category_ids)
    end

    def can_flag_chat_message?(chat_message)
      if !authenticated? || !chat_message || chat_message.trashed? || !chat_message.user
        return false
      end
      return false if chat_message.user.staff? && !SiteSetting.allow_flagging_staff
      return false if chat_message.user_id == @user.id

      (can_flag_chat_messages? || SiteSetting.allow_all_users_to_flag_illegal_content) &&
        can_flag_in_chat_channel?(chat_message.chat_channel)
    end

    def chat_flag_types
      @chat_flag_types ||= PostActionType.flag_types
    end

    def can_flag_message_as?(chat_message, flag_type_id, opts)
      return false if flag_type_id == chat_flag_types[:illegal] && SiteSetting.dsa_reporting_enabled

      return false if !is_staff? && (opts[:take_action] || opts[:queue_for_review])

      if can_only_flag_chat_messages_as_illegal? && flag_type_id != chat_flag_types[:illegal]
        return false
      end

      if flag_type_id == chat_flag_types[:notify_user]
        is_warning = ActiveRecord::Type::Boolean.new.deserialize(opts[:is_warning])

        return false if is_warning && !is_staff?
      end

      true
    end

    def can_delete_chat?(message, chatable)
      return false if @user.silenced?
      return false if !can_modify_channel_message?(message.chat_channel)
      return false if !is_admin? && !can_preview_chat_channel?(message.chat_channel)

      if message.user_id == current_user.id
        can_delete_own_chats?(chatable)
      else
        can_delete_other_chats?(chatable)
      end
    end

    def can_delete_own_chats?(chatable)
      return false if (SiteSetting.max_post_deletions_per_day < 1)
      return true if can_moderate_chat?(chatable)

      true
    end

    def can_delete_other_chats?(chatable)
      return true if can_moderate_chat?(chatable)

      false
    end

    def can_restore_chat?(message, chatable)
      return false if @user.silenced?
      return false if !can_modify_channel_message?(message.chat_channel)
      return false if !is_admin? && !can_preview_chat_channel?(message.chat_channel)

      if message.user_id == current_user.id
        case chatable
        when Category
          return message.deleted_by_id == current_user.id || can_moderate_chat?(chatable)
        when Chat::DirectMessage
          return message.deleted_by_id == current_user.id || is_staff?
        end
      end

      can_delete_other_chats?(chatable)
    end

    def can_restore_other_chats?(chatable)
      can_moderate_chat?(chatable)
    end

    def can_edit_chat?(message)
      return false if !can_preview_chat_channel?(message.chat_channel)

      (message.user_id == @user.id && !@user.silenced?) || is_admin?
    end

    def can_broadcast_chat_message?(message)
      return false if !@user&.upcoming_change_enabled?(:chat_thread_improvements)
      return false if !can_preview_chat_channel?(message.chat_channel)
      return false if !can_see_chat_message_thread?(message)

      can_post_in_chatable?(message.chat_channel.chatable) &&
        (can_edit_chat?(message) || can_moderate_chat?(message.chat_channel.chatable))
    end

    def can_react?
      can_create_chat_message?
    end

    def can_delete_category?(category)
      super && category.deletable_for_chat?
    end

    def can_remove_members?(channel)
      is_admin? && (channel.category_channel? || channel.direct_message_group?)
    end

    def can_manage_chat_channel_pins?(channel, post_allowed_category_ids: nil)
      return false unless can_chat?
      return false unless can_join_chat_channel?(channel, post_allowed_category_ids:)

      if channel.direct_message_channel?
        true
      else
        @user.in_any_groups?(SiteSetting.chat_pinning_messages_allowed_groups_map)
      end
    end

    def can_manage_chat_message_pin?(message)
      return false if !can_see_chat_message_thread?(message)

      can_manage_chat_channel_pins?(message.chat_channel)
    end

    # Replies of a deleted effective thread are only readable by channel moderators,
    # so pinning or unpinning one must follow the same visibility.
    def can_see_chat_message_thread?(message)
      return true if message.thread.blank?
      return true if can_moderate_chat?(message.chat_channel.chatable)

      can_see_chat_thread?(message.thread)
    end
  end
end
