# frozen_string_literal: true

module DiscourseMcp
  module Tools
    class SetTopicClosed
      REQUIRED_SCOPES = [Scopes::MODERATION_WRITE].freeze
      INPUT_SCHEMA =
        SchemaDefinition.object(
          topic_id: SchemaDefinition.integer(minimum: 1),
          closed: SchemaDefinition::BOOLEAN,
        )
      OUTPUT_SCHEMA =
        SchemaDefinition.object(
          topic_id: SchemaDefinition.integer,
          closed: SchemaDefinition::BOOLEAN,
          archived: SchemaDefinition::BOOLEAN,
        )

      def self.call(arguments:, request_context:)
        topic = Topic.find_by(id: arguments.fetch("topic_id"))
        guardian = request_context.guardian
        raise Discourse::NotFound unless topic

        TopicStatusUpdater.set_closed(
          topic:,
          guardian:,
          closed: arguments.fetch("closed"),
        ) do |current|
          ToolHelpers.ensure_private_message_scope!(current, request_context, access: :write)
        end
        ToolHelpers.text_and_structured(
          topic_id: topic.id,
          closed: topic.closed,
          archived: topic.archived,
        )
      rescue Discourse::NotFound
        raise ToolError, I18n.t("mcp.errors.topic_not_found")
      end
    end

    class SetTopicPin
      REQUIRED_SCOPES = [Scopes::MODERATION_WRITE].freeze
      INPUT_SCHEMA =
        SchemaDefinition.object(
          topic_id: SchemaDefinition.integer(minimum: 1),
          mode: SchemaDefinition.string(enum: %w[category global unpin]),
        )
      OUTPUT_SCHEMA =
        SchemaDefinition.object(
          topic_id: SchemaDefinition.integer,
          pinned: SchemaDefinition::BOOLEAN,
          pinned_globally: SchemaDefinition::BOOLEAN,
          pinned_until: SchemaDefinition.string(nullable: true),
        )

      def self.call(arguments:, request_context:)
        topic = Topic.find_by(id: arguments.fetch("topic_id"))
        guardian = request_context.guardian
        raise Discourse::NotFound unless topic

        TopicStatusUpdater.set_pin(topic:, guardian:, mode: arguments.fetch("mode")) do |current|
          ToolHelpers.ensure_private_message_scope!(current, request_context, access: :write)
        end
        ToolHelpers.text_and_structured(
          topic_id: topic.id,
          pinned: topic.pinned_at.present?,
          pinned_globally: topic.pinned_globally,
          pinned_until: topic.pinned_until&.iso8601,
        )
      rescue Discourse::NotFound
        raise ToolError, I18n.t("mcp.errors.topic_not_found")
      end
    end

    class CreateTopic
      REQUIRED_SCOPES = [Scopes::CONTENT_WRITE].freeze
      INPUT_SCHEMA =
        SchemaDefinition.object(
          required: %w[title raw],
          title: SchemaDefinition.string(min_length: 1, max_length: 300),
          raw: SchemaDefinition.string(min_length: 1, max_length: 30_000),
          category_id: SchemaDefinition.integer,
          tags: SchemaDefinition.array(items: SchemaDefinition.string, max_items: 10),
          author_username: SchemaDefinition.string(min_length: 1, max_length: 60),
        )
      OUTPUT_SCHEMA =
        SchemaDefinition.object(
          queued: SchemaDefinition::BOOLEAN,
          id: SchemaDefinition.integer(nullable: true),
          topic_id: SchemaDefinition.integer(nullable: true),
          slug: SchemaDefinition.string(nullable: true),
          title: SchemaDefinition.string,
          username: SchemaDefinition.string,
          requested_author: SchemaDefinition.string(nullable: true),
          author_applied: SchemaDefinition::BOOLEAN_OR_NULL,
        )

      def self.call(arguments:, request_context:)
        user = request_context.user
        ToolHelpers.ensure_current_author!(arguments, user)
        submitted_title = arguments.fetch("title")
        submission =
          NewPostManager.create_topic!(
            guardian: request_context.guardian,
            title: submitted_title,
            raw: arguments.fetch("raw"),
            category_id: arguments["category_id"],
            tags: Array(arguments["tags"]),
          )
        ToolHelpers.text_and_structured(
          **topic_fields(submission, submitted_title),
          **ToolHelpers.author_fields(arguments, user),
        )
      rescue NewPostManager::SubmissionFailed => error
        raise ToolError, error.message.presence || I18n.t("mcp.errors.post_not_created")
      end

      def self.topic_fields(submission, submitted_title)
        if ToolHelpers.queued?(submission)
          { queued: true, id: nil, topic_id: nil, slug: nil, title: submitted_title }
        else
          post = submission.post
          topic = post.topic
          { queued: false, id: post.id, topic_id: topic.id, slug: topic.slug, title: topic.title }
        end
      end
      private_class_method :topic_fields
    end

    class ReplyTopic
      REQUIRED_SCOPES = [Scopes::CONTENT_WRITE].freeze
      INPUT_SCHEMA =
        SchemaDefinition.object(
          required: %w[topic_id raw],
          topic_id: SchemaDefinition.integer(minimum: 1),
          raw: SchemaDefinition.string(min_length: 1, max_length: 30_000),
          reply_to_post_number: SchemaDefinition.integer(minimum: 1),
          author_username: SchemaDefinition.string(min_length: 1, max_length: 60),
        )
      OUTPUT_SCHEMA =
        SchemaDefinition.object(
          queued: SchemaDefinition::BOOLEAN,
          id: SchemaDefinition.integer(nullable: true),
          topic_id: SchemaDefinition.integer,
          post_number: SchemaDefinition.integer(nullable: true),
          username: SchemaDefinition.string,
          requested_author: SchemaDefinition.string(nullable: true),
          author_applied: SchemaDefinition::BOOLEAN_OR_NULL,
        )

      def self.call(arguments:, request_context:)
        user = request_context.user
        ToolHelpers.ensure_current_author!(arguments, user)
        topic = Topic.find_by(id: arguments.fetch("topic_id"))
        if topic.blank? || !request_context.guardian.can_see?(topic)
          raise ToolError, I18n.t("mcp.errors.topic_not_found")
        end
        ToolHelpers.ensure_private_message_scope!(topic, request_context, access: :write)

        submission =
          NewPostManager.create_reply!(
            guardian: request_context.guardian,
            topic:,
            raw: arguments.fetch("raw"),
            reply_to_post_number: arguments["reply_to_post_number"],
          ) do |candidate|
            ToolHelpers.ensure_private_message_scope!(candidate, request_context, access: :write)
          end
        ToolHelpers.text_and_structured(
          **reply_fields(submission),
          topic_id: topic.id,
          **ToolHelpers.author_fields(arguments, user),
        )
      rescue NewPostManager::SubmissionFailed => error
        raise ToolError, error.message.presence || I18n.t("mcp.errors.post_not_created")
      end

      def self.reply_fields(submission)
        if ToolHelpers.queued?(submission)
          { queued: true, id: nil, post_number: nil }
        else
          post = submission.post
          { queued: false, id: post.id, post_number: post.post_number }
        end
      end
      private_class_method :reply_fields
    end

    class EditPost
      REQUIRED_SCOPES = [Scopes::CONTENT_WRITE].freeze
      INPUT_SCHEMA =
        SchemaDefinition.object(
          required: %w[post_id raw],
          post_id: SchemaDefinition.integer(minimum: 1),
          raw: SchemaDefinition.string(min_length: 1, max_length: 30_000),
          edit_reason: SchemaDefinition.string(max_length: 500),
        )
      OUTPUT_SCHEMA =
        SchemaDefinition.object(
          id: SchemaDefinition.integer,
          topic_id: SchemaDefinition.integer,
          post_number: SchemaDefinition.integer,
          raw: SchemaDefinition.string,
          updated_at: SchemaDefinition.string,
          edit_reason: SchemaDefinition.string(nullable: true),
        )

      def self.call(arguments:, request_context:)
        post = Post.find_by(id: arguments.fetch("post_id").to_i)
        raise DiscourseMcp::ToolError, I18n.t("mcp.errors.post_not_found") if post.blank?

        success =
          PostRevisor.edit_content!(
            post:,
            guardian: request_context.guardian,
            raw: arguments.fetch("raw"),
            edit_reason: arguments["edit_reason"].presence,
          ) do |candidate|
            ToolHelpers.ensure_private_message_scope!(
              candidate.topic,
              request_context,
              access: :write,
            )
          end
        raise ToolError, post.errors.full_messages.join(", ") if !success
        ToolHelpers.text_and_structured(
          id: post.id,
          topic_id: post.topic_id,
          post_number: post.post_number,
          raw: post.raw,
          updated_at: post.updated_at.iso8601,
          edit_reason: post.edit_reason,
        )
      rescue PostRevisor::ContentEditNotAllowed
        raise DiscourseMcp::ToolError, I18n.t("mcp.errors.post_not_found")
      end
    end

    class UpdateTopic
      REQUIRED_SCOPES = [Scopes::CONTENT_WRITE].freeze
      INPUT_SCHEMA =
        SchemaDefinition.object(
          required: %w[topic_id],
          topic_id: SchemaDefinition.integer(minimum: 1),
          title: SchemaDefinition.string(min_length: 1, max_length: 300),
          category_id: SchemaDefinition.integer(minimum: 0),
          tags:
            SchemaDefinition.array(
              items: SchemaDefinition.string(min_length: 1, max_length: 100),
              max_items: 10,
            ),
          featured_link: SchemaDefinition.string(max_length: 2_048),
          original_title: SchemaDefinition.string(max_length: 300),
          original_tags:
            SchemaDefinition.array(
              items: SchemaDefinition.string(min_length: 1, max_length: 100),
              max_items: 10,
            ),
        )
      OUTPUT_SCHEMA =
        SchemaDefinition.object(
          success: SchemaDefinition::BOOLEAN,
          topic_id: SchemaDefinition.integer,
          updated_fields: SchemaDefinition.array(items: SchemaDefinition.string),
          topic: SchemaDefinition::OBJECT,
        )

      def self.call(arguments:, request_context:)
        topic = Topic.find_by(id: arguments.fetch("topic_id"))
        raise ToolError, I18n.t("mcp.errors.topic_not_found") if topic.blank?

        guardian = request_context.guardian
        original_values =
          arguments
            .slice("original_title", "original_tags")
            .transform_keys { |key| key.delete_prefix("original_").to_sym }
        updated_fields =
          PostRevisor.update_topic_metadata!(
            topic:,
            guardian:,
            attributes: arguments.symbolize_keys,
            original_values:,
          ) do |candidate|
            ToolHelpers.ensure_private_message_scope!(candidate, request_context, access: :write)
          end
        visible_tag_ids = ToolHelpers.visible_tag_ids([topic], guardian)
        ToolHelpers.text_and_structured(
          success: true,
          topic_id: topic.id,
          updated_fields:,
          topic: {
            id: topic.id,
            title: topic.title,
            slug: topic.slug,
            category_id: topic.category_id,
            destination_category_id: topic.shared_draft&.category_id,
            tags: topic.tags.select { |tag| visible_tag_ids.include?(tag.id) }.map(&:name),
            featured_link: topic.featured_link,
          },
        )
      rescue PostRevisor::TopicMetadataError => error
        message =
          case error.reason
          when :edit_conflict
            I18n.t("edit_conflict")
          when :nothing_to_update
            I18n.t("mcp.errors.topic_update_required")
          when :not_found
            I18n.t("mcp.errors.topic_not_found")
          else
            error.message
          end
        raise ToolError, message
      end
    end

    class SetPostDeleted
      REQUIRED_SCOPES = [Scopes::CONTENT_WRITE].freeze
      INPUT_SCHEMA =
        SchemaDefinition.object(
          post_id: SchemaDefinition.integer(minimum: 1),
          deleted: SchemaDefinition::BOOLEAN,
        )
      OUTPUT_SCHEMA =
        SchemaDefinition.object(
          post_id: SchemaDefinition.integer,
          deleted: SchemaDefinition::BOOLEAN,
        )

      def self.call(arguments:, request_context:)
        deleted = arguments.fetch("deleted")
        post =
          PostDestroyer.set_deleted_by_author(
            post_id: arguments.fetch("post_id").to_i,
            guardian: request_context.guardian,
            deleted:,
          ) do |candidate|
            ToolHelpers.ensure_private_message_scope!(
              candidate.topic,
              request_context,
              access: :write,
            )
          end
        raise DiscourseMcp::ToolError, "Post not found" if post.blank?
        ToolHelpers.text_and_structured(post_id: post.id, deleted:)
      end
    end
  end
end
