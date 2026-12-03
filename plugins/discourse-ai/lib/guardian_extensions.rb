# frozen_string_literal: true

module DiscourseAi
  module GuardianExtensions
    def can_see_summary?(target, cached_summary: nil)
      return false if !SiteSetting.ai_summarization_enabled

      if target.class == Topic && target.private_message?
        return false if !in_any_groups?(SiteSetting.ai_pm_summarization_allowed_groups_map)
      end

      can_summarize = can_request_summary?
      return true if can_summarize
      return false if cached_summary.nil?

      cached_summary.present? && !cached_summary.outdated
    end

    def can_see_gists?
      return false if !SiteSetting.ai_summarization_enabled
      return false if !SiteSetting.ai_summary_gists_enabled

      if (ai_agent = AiAgent.find_by_id_from_cache(SiteSetting.ai_summary_gists_agent)).blank?
        return false
      end

      in_any_groups?(ai_agent.allowed_group_ids.to_a)
    end

    def can_request_gists?
      return false if !SiteSetting.ai_summarization_enabled
      return false if !SiteSetting.ai_summary_gists_enabled
      return false if !AiAgent.exists?(id: SiteSetting.ai_summary_gists_agent)

      is_staff?
    end

    def can_regenerate_summary?
      return false if !SiteSetting.ai_summarization_enabled
      return false if !AiAgent.exists?(id: SiteSetting.ai_summarization_agent)

      is_staff?
    end

    def can_request_summary?
      return false if anonymous?

      if (ai_agent = AiAgent.find_by_id_from_cache(SiteSetting.ai_summarization_agent)).blank?
        return false
      end

      in_any_groups?(ai_agent.allowed_group_ids.to_a)
    end

    def can_request_chat_summary?
      return false if anonymous?
      return false if !SiteSetting.ai_summarization_enabled

      if (ai_agent = AiAgent.find_by_id_from_cache(SiteSetting.ai_chat_summarization_agent)).blank?
        return false
      end

      in_any_groups?(ai_agent.allowed_group_ids.to_a)
    end

    def can_debug_ai_bot_conversation?(target)
      return false if anonymous?

      return false if !can_see?(target)

      if !SiteSetting.discourse_ai_enabled || !SiteSetting.ai_bot_enabled ||
           !SiteSetting.ai_bot_debugging_allowed_groups_map.any?
        return false
      end

      in_any_groups?(SiteSetting.ai_bot_debugging_allowed_groups_map)
    end

    def can_send_pm_to_ai_bot?(target)
      return false if anonymous?
      return false if !SiteSetting.discourse_ai_enabled || !SiteSetting.ai_bot_enabled
      return false if !target.is_a?(::User)

      DiscourseAi::AiBot::EntryPoint.personal_message_bot_user_ids(user).include?(target.id)
    end

    def can_share_ai_bot_conversation?(target)
      return false if anonymous?

      if !SiteSetting.discourse_ai_enabled || !SiteSetting.ai_bot_enabled ||
           !SiteSetting.ai_bot_public_sharing_allowed_groups_map.any?
        return false
      end

      return false if !in_any_groups?(SiteSetting.ai_bot_public_sharing_allowed_groups_map)

      # In future we may add other valid targets for AI conversation sharing,
      # for now we only support topics.
      if target.is_a?(Topic)
        return false if !target.private_message?
        return false if target.topic_allowed_groups.exists?
        allowed_user_ids = target.topic_allowed_users.pluck(:user_id)

        # not in PM
        return false if !allowed_user_ids.include?(user.id)

        # other people in PM
        return false if allowed_user_ids.any? { |id| id > 0 && id != user.id }

        # no bot in the PM
        bot_ids = DiscourseAi::AiBot::EntryPoint.all_bot_ids
        return false if allowed_user_ids.none? { |id| bot_ids.include?(id) }

        # other content in PM
        return false if target.posts.where("user_id > 0 and user_id <> ?", user.id).exists?
      else
        return false
      end

      true
    end

    def can_inspect_ai_shares?(owner)
      return false if anonymous? || !owner

      owner.id == user.id || is_admin?
    end

    def can_destroy_shared_ai_bot_conversation?(conversation)
      return false if anonymous?

      conversation.user_id == user.id || is_admin?
    end

    def can_author_ai_artifacts?
      return false if anonymous?
      return false if !AiArtifact.enabled?
      return false if user.silenced? || user.suspended?

      is_admin? || in_any_groups?(SiteSetting.ai_artifact_authoring_allowed_groups_map)
    end

    def can_create_ai_artifact_on?(post)
      return false if !can_author_ai_artifacts?
      return false if post.blank? || post.user_id != user.id
      return false if post.deleted_at || post.user_deleted

      topic = post.topic
      return false if topic.blank? || topic.deleted_at || topic.archived?

      can_see_post?(post) && can_edit_post?(post)
    end

    # Direct authoring is owner-only; the agent update tool supports collaboration.
    def can_edit_ai_artifact?(artifact)
      return false if anonymous? || !artifact

      artifact.user_id == user.id && can_create_ai_artifact_on?(artifact.post)
    end
  end
end
