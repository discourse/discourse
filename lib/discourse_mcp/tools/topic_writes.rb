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
        ToolHelpers.text_and_structured(
          set!(arguments, guardian: request_context.guardian) do |topic|
            ToolHelpers.ensure_private_message_scope!(topic, request_context, access: :write)
          end,
        )
      end

      def self.set!(
        arguments,
        guardian:,
        actor: guardian.user,
        message: nil,
        private_messages: true
      )
        topic = Topic.find_by(id: arguments.fetch("topic_id"))
        unless topic && guardian.can_see?(topic)
          raise ToolError, I18n.t("mcp.errors.topic_not_found")
        end
        yield topic if block_given?
        if !private_messages && topic.private_message?
          raise ToolError, I18n.t("mcp.errors.topic_not_found")
        end
        guardian.ensure_can_close_topic!(topic)
        closed = arguments.fetch("closed")
        raise Discourse::InvalidParameters.new(:closed) if [true, false].exclude?(closed)

        if topic.closed != closed
          opts = {}
          opts[:message] = message if message.present?
          topic.update_status("closed", closed, actor, opts)
        end
        topic.reload
        { topic_id: topic.id, closed: topic.closed, archived: topic.archived }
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
        ToolHelpers.text_and_structured(
          set!(arguments, guardian: request_context.guardian) do |topic|
            ToolHelpers.ensure_private_message_scope!(topic, request_context, access: :write)
          end,
        )
      end

      def self.set!(arguments, guardian:, actor: guardian.user, private_messages: true)
        topic = Topic.find_by(id: arguments.fetch("topic_id"))
        unless topic && guardian.can_see?(topic)
          raise ToolError, I18n.t("mcp.errors.topic_not_found")
        end
        yield topic if block_given?
        if !private_messages && topic.private_message?
          raise ToolError, I18n.t("mcp.errors.topic_not_found")
        end
        mode = arguments.fetch("mode")
        raise Discourse::InvalidParameters.new(:mode) if %w[category global unpin].exclude?(mode)
        if mode == "global"
          guardian.ensure_can_moderate!(topic)
        else
          guardian.ensure_can_pin_unpin_topic!(topic)
        end

        topic.update_status(mode == "global" ? "pinned_globally" : "pinned", mode != "unpin", actor)
        topic.reload
        {
          topic_id: topic.id,
          pinned: topic.pinned_at.present?,
          pinned_globally: topic.pinned_globally,
          pinned_until: topic.pinned_until&.iso8601,
        }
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
        ToolHelpers.text_and_structured(create!(arguments, guardian: request_context.guardian))
      end

      def self.create!(arguments, guardian:)
        user = guardian.user or raise Discourse::InvalidAccess
        ToolHelpers.ensure_current_author!(arguments, user)
        category_id = arguments["category_id"]
        if category_id
          guardian.ensure_can_create!(Topic)
          # NewPostManager raises ActiveRecord::RecordNotFound for a missing category.
          category = Category.find_by(id: category_id)
          if category.blank? || !guardian.can_see_category?(category)
            raise Discourse::InvalidParameters.new(:category_id)
          end
        end
        submitted_title = arguments.fetch("title")
        submission =
          ToolHelpers.submit_post!(
            user,
            title: submitted_title,
            raw: arguments.fetch("raw"),
            category: category_id,
            tags: Array(arguments["tags"]),
          )
        {
          **topic_fields(submission, submitted_title),
          **ToolHelpers.author_fields(arguments, user),
        }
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
        ToolHelpers.text_and_structured(
          reply!(arguments, guardian: request_context.guardian) do |topic|
            ToolHelpers.ensure_private_message_scope!(topic, request_context, access: :write)
          end,
        )
      end

      def self.reply!(arguments, guardian:, private_messages: true)
        user = guardian.user or raise Discourse::InvalidAccess
        ToolHelpers.ensure_current_author!(arguments, user)
        topic = Topic.find_by(id: arguments.fetch("topic_id"))
        if topic.blank? || !guardian.can_see?(topic)
          raise ToolError, I18n.t("mcp.errors.topic_not_found")
        end
        yield topic if block_given?
        if !private_messages && topic.private_message?
          raise ToolError, I18n.t("mcp.errors.topic_not_found")
        end
        submission =
          ToolHelpers.submit_post!(
            user,
            topic_id: topic.id,
            raw: arguments.fetch("raw"),
            reply_to_post_number: arguments["reply_to_post_number"],
          )
        {
          **reply_fields(submission),
          topic_id: topic.id,
          **ToolHelpers.author_fields(arguments, user),
        }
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
        ToolHelpers.text_and_structured(
          edit!(
            arguments,
            guardian: request_context.guardian,
            not_allowed_error: I18n.t("mcp.errors.post_not_found"),
          ) do |post|
            ToolHelpers.ensure_private_message_scope!(post.topic, request_context, access: :write)
          end,
        )
      end

      def self.edit!(
        arguments,
        guardian:,
        actor: guardian.user,
        private_messages: true,
        allow_title: false,
        require_raw: true,
        not_allowed_error: nil,
        failure_message: nil
      )
        post = Post.find_by(id: arguments.fetch("post_id").to_i)
        if post.blank? || post.topic.blank? || !guardian.can_see?(post.topic) ||
             !guardian.can_see?(post)
          raise DiscourseMcp::ToolError, I18n.t("mcp.errors.post_not_found")
        end
        yield post if block_given?
        if !private_messages && post.topic.private_message?
          raise DiscourseMcp::ToolError, I18n.t("mcp.errors.post_not_found")
        end
        if !guardian.can_edit_post?(post)
          raise DiscourseMcp::ToolError, not_allowed_error if not_allowed_error.present?
          raise Discourse::InvalidAccess
        end

        fields = {}
        if require_raw
          fields[:raw] = arguments.fetch("raw")
        elsif arguments["raw"].present?
          fields[:raw] = arguments["raw"]
        end
        if allow_title && arguments["title"].present?
          if arguments["title"] != post.topic.title && !guardian.can_edit_topic?(post.topic)
            raise Discourse::InvalidAccess
          end
          fields[:title] = arguments["title"]
        end
        fields[:edit_reason] = arguments["edit_reason"] if arguments["edit_reason"].present?
        success = PostRevisor.new(post, post.topic).revise!(actor, fields, guardian:)
        if !success
          message =
            post.errors.full_messages.join(", ").presence ||
              post.topic.errors.full_messages.join(", ").presence || failure_message ||
              I18n.t("errors.messages.invalid")
          raise ToolError, message
        end
        post.reload
        {
          id: post.id,
          topic_id: post.topic_id,
          post_number: post.post_number,
          raw: post.raw,
          updated_at: post.updated_at.iso8601,
          edit_reason: post.edit_reason,
        }
      end
    end

    class UpdateTopic
      REQUIRED_SCOPES = [Scopes::CONTENT_WRITE].freeze
      MUTABLE_FIELDS = %w[title category_id tags featured_link].freeze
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
        ToolHelpers.text_and_structured(
          update!(arguments, guardian: request_context.guardian) do |topic|
            ToolHelpers.ensure_private_message_scope!(topic, request_context, access: :write)
          end,
        )
      end

      def self.update!(arguments, guardian:, private_messages: true)
        user = guardian.user or raise Discourse::InvalidAccess
        topic = Topic.find_by(id: arguments.fetch("topic_id"))
        if topic.blank? || !guardian.can_see?(topic)
          raise ToolError, I18n.t("mcp.errors.topic_not_found")
        end

        yield topic if block_given?
        if !private_messages && topic.private_message?
          raise ToolError, I18n.t("mcp.errors.topic_not_found")
        end
        guardian.ensure_can_edit!(topic)
        verify_original_values!(topic, arguments, guardian)
        changes = requested_changes(topic, arguments, guardian)
        shared_draft = topic.shared_draft
        destination_category_id = changes.delete("category_id") if shared_draft
        updated_fields = changes.keys
        updated_fields << "category_id" if destination_category_id
        raise ToolError, I18n.t("mcp.errors.topic_update_required") if updated_fields.empty?

        Topic.transaction do
          shared_draft.update!(category_id: destination_category_id) if destination_category_id

          if changes.present?
            category_changed = changes.key?("category_id")
            revisor = PostRevisor.new(topic.first_post, topic)
            success = revisor.revise!(user, changes.symbolize_keys, guardian:, validate_post: false)
            if !success
              raise ToolError,
                    TopicCategoryChangeValidator.safe_revision_errors(
                      topic:,
                      guardian:,
                      category_changed:,
                    ).join(", ")
            end
            updated_fields.delete("tags") if category_changed && !revisor.topic_tags_changed?
          end
        end

        topic.reload
        visible_tag_ids = ToolHelpers.visible_tag_ids([topic], guardian)
        {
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
        }
      end

      def self.verify_original_values!(topic, arguments, guardian)
        if arguments.key?("original_title") && arguments["original_title"] != topic.title
          raise ToolError, I18n.t("edit_conflict")
        end
        visible_tag_ids = ToolHelpers.visible_tag_ids([topic], guardian)
        visible_tag_names =
          topic.tags.select { |tag| visible_tag_ids.include?(tag.id) }.map(&:name).sort
        if arguments.key?("original_tags") && arguments["original_tags"].sort != visible_tag_names
          raise ToolError, I18n.t("edit_conflict")
        end
      end
      private_class_method :verify_original_values!

      def self.requested_changes(topic, arguments, guardian)
        changes = arguments.slice(*MUTABLE_FIELDS)
        changes.delete("title") if changes["title"] == topic.title
        current_category_id = topic.shared_draft&.category_id || topic.category_id
        changes.delete("category_id") if changes["category_id"].to_i == current_category_id.to_i
        moving = changes.key?("category_id") && !topic.shared_draft
        if changes.key?("tags") && !moving &&
             PostRevisor.tag_change_noop?(topic, changes["tags"], guardian:)
          changes.delete("tags")
        end
        changes.delete("featured_link") if changes["featured_link"] == topic.featured_link

        if changes.key?("category_id")
          category_validation =
            TopicCategoryChangeValidator.call(
              topic:,
              category_id: changes["category_id"],
              guardian:,
              tag_names: changes.fetch("tags", topic.tags.map(&:name)),
              tags_changed: changes.key?("tags"),
            )
          if !category_validation.success?
            raise Discourse::InvalidAccess if category_validation.status == :forbidden

            raise ToolError, category_validation.error
          end
        end
        changes
      end
      private_class_method :requested_changes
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
        ToolHelpers.text_and_structured(
          set!(arguments, guardian: request_context.guardian) do |topic|
            ToolHelpers.ensure_private_message_scope!(topic, request_context, access: :write)
          end,
        )
      end

      def self.set!(arguments, guardian:, private_messages: true)
        user = guardian.user or raise Discourse::InvalidAccess
        deleted = arguments.fetch("deleted")
        raise Discourse::InvalidParameters.new(:deleted) if [true, false].exclude?(deleted)

        posts = deleted ? Post.all : Post.with_deleted
        post = posts.find_by(id: arguments.fetch("post_id").to_i, user_id: user.id)
        raise DiscourseMcp::ToolError, I18n.t("mcp.errors.post_not_found") if post.blank?
        post.topic ||= Topic.with_deleted.find_by(id: post.topic_id)
        raise DiscourseMcp::ToolError, I18n.t("mcp.errors.post_not_found") if post.topic.blank?

        yield post.topic if block_given?
        if !private_messages && post.topic.private_message?
          raise DiscourseMcp::ToolError, I18n.t("mcp.errors.post_not_found")
        end

        if deleted
          if !guardian.can_see?(post.topic)
            raise DiscourseMcp::ToolError, I18n.t("mcp.errors.post_not_found")
          end
          raise Discourse::InvalidAccess if !guardian.can_delete_post_or_topic?(post)
        else
          raise Discourse::InvalidAccess if !guardian.can_recover_post?(post)
        end

        unless guardian.can_moderate_topic?(post.topic)
          RateLimiter.new(
            user,
            "delete_post_per_min",
            SiteSetting.max_post_deletions_per_minute,
            1.minute,
          ).performed!
          RateLimiter.new(
            user,
            "delete_post_per_day",
            SiteSetting.max_post_deletions_per_day,
            1.day,
          ).performed!
        end

        if deleted
          PostDestroyer.new(user, post).destroy
        else
          PostDestroyer.new(user, post).recover
        end
        { post_id: post.id, deleted: }
      end
    end
  end
end
