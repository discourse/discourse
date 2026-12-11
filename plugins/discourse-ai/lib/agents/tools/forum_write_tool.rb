# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class ForumWriteTool < Tool
        def self.requires_approval?
          true
        end

        def requester_only_approval?
          @requester_only_approval == true
        end

        def validation_error
          @requester_only_approval = false
          guardian = requester_guardian!
          validate_approval_destinations!(guardian)
          return if !requester_only_approval? || guardian.is_staff?

          error_response(I18n.t("discourse_ai.ai_bot.forum_write.requester_approval_required"))
        rescue Discourse::NotFound => error
          error_response(error.message)
        rescue Discourse::InvalidAccess
          error_response(I18n.t("invalid_access"))
        end

        def parameters_for_approval
          return super if !@approval_reply_parent

          super.merge(approval_reply_parent: @approval_reply_parent)
        end

        private

        def validate_approval_reply_parent!(topic, guardian)
          return if parameters[:reply_to_post_number].nil?

          parent_number = Discourse::Utils.exact_integer(parameters[:reply_to_post_number])
          parent = Post.find_by(topic_id: topic.id, post_number: parent_number)
          ensure_visible_reply_parent!(parent, guardian)

          validate_approval_whisper!(parent, guardian)
          @approval_reply_parent = [parent.id, parent.post_type]
        end

        def ensure_reply_parent!(parent, guardian)
          return if parameters[:reply_to_post_number].nil?

          ensure_visible_reply_parent!(parent, guardian)
          if context.reviewable_id &&
               parameters[:approval_reply_parent] != [parent.id, parent.post_type]
            raise Discourse::InvalidAccess
          end
          ensure_whisper_write_access!(parent, guardian)
        end

        def ensure_visible_reply_parent!(parent, guardian)
          return if parent && guardian.can_see?(parent)

          raise Discourse::NotFound, I18n.t("mcp.errors.post_not_found")
        end

        def validate_approval_destinations!(guardian)
          topic = Topic.find_by(id: Discourse::Utils.exact_integer(parameters[:topic_id]))
          validate_approval_topic!(topic, guardian)
          topic
        end

        def validate_approval_whisper!(post, guardian)
          return unless post&.whisper?

          ensure_whisper_write_access!(post, guardian)
          @requester_only_approval = true
        end

        def ensure_whisper_write_access!(post, guardian)
          return unless post&.whisper?

          guardian.ensure_can_see!(post)
          ensure_private_write_context!(guardian)
        end

        def validate_approval_topic!(topic, guardian, allow_deleted: false)
          if !topic || !guardian.can_see_topic?(topic, !allow_deleted)
            raise Discourse::NotFound, I18n.t("mcp.errors.topic_not_found")
          end
          return unless restricted_topic?(topic)

          ensure_topic_write_access!(topic, guardian)
          @requester_only_approval = true
        end

        def validate_approval_category!(category_id, guardian)
          category = Category.secured(guardian).find_by(id: category_id)
          raise Discourse::NotFound, I18n.t("mcp.errors.category_not_found") unless category
          if category.read_restricted?
            ensure_private_write_context!(guardian)
            @requester_only_approval = true
          end
          category
        end

        def requester_guardian!
          user = context.user
          raise Discourse::InvalidAccess unless user && User.human_user_id?(user.id)

          current_guardian = context.guardian || user.guardian
          raise Discourse::InvalidAccess unless current_guardian.user == user

          current_guardian
        end

        def ensure_topic_write_access!(topic, guardian)
          return unless restricted_topic?(topic)

          ensure_private_write_context!(guardian)
          if topic.private_message? &&
               !Topic.with_deleted.private_messages_for_user(guardian.user).exists?(id: topic.id)
            raise Discourse::InvalidAccess
          end
        end

        def restricted_topic?(topic)
          topic &&
            (
              topic.private_message? || topic.read_restricted_category? ||
                topic.shared_draft.present?
            )
        end

        def ensure_private_write_context!(guardian)
          user = guardian.user
          if context.reviewable_id && context.feature_context[:approval_approver_id] != user.id
            raise Discourse::InvalidAccess
          end
          raise Discourse::InvalidAccess unless private_conversation_for?(user)
        end

        def ensure_unrestricted_tags!(guardian, tag_names, existing_tags: [])
          affected_tags = existing_tags
          if tag_names.present?
            names = DiscourseTagging.tags_for_saving(tag_names, guardian, unlimited: true)
            supplied_tags = Tag.where_name(names).includes(:target_tag).to_a
            affected_tags += supplied_tags + supplied_tags.filter_map(&:target_tag)
          end
          visible = DiscourseTagging.visible_tag_ids(affected_tags)
          raise Discourse::InvalidAccess if affected_tags.any? { |tag| visible.exclude?(tag.id) }
        end

        def post_author_fields(user, requested_author)
          if requested_author.present? &&
               !(requested_author.is_a?(String) && user.username.casecmp?(requested_author))
            raise NewPostManager::SubmissionFailed,
                  I18n.t("mcp.errors.author_must_match", username: user.username)
          end

          {
            username: user.username,
            requested_author:,
            author_applied: requested_author.present? ? true : nil,
          }
        end

        def integer_parameter!(name, minimum: 1)
          value = Discourse::Utils.exact_integer(parameters[name])
          raise Discourse::InvalidParameters.new(name) unless value && value >= minimum

          value
        end

        def posting_error(error)
          error_response(error.message.presence || I18n.t("mcp.errors.post_not_created"))
        end
      end
    end
  end
end
