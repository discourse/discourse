# frozen_string_literal: true

module DiscourseMcp
  module Tools
    module ModerationSupport
      PER_PAGE = 10
      STATUSES = %w[pending approved rejected ignored deleted reviewed all].freeze
      FILTER_KEYS = %w[
        priority
        username
        reviewed_by
        claimed_by
        type
        sort_order
        flagged_by
        score_type
      ].freeze
      CORE_ADDITIONAL_FIELDS = {
        "revise_and_reject_post" => %w[revise_reason revise_feedback revise_custom_reason],
      }.freeze

      module_function

      def ensure_queue_access!(guardian)
        guardian.ensure_can_see_review_queue!
      end

      def private_messages?(request_context)
        request_context.has_scopes?(Scopes::PRIVATE_MESSAGES_READ)
      end

      def without_private_messages(scope, private_messages)
        return scope if private_messages

        private_message_topic_ids =
          Topic.unscoped.where(archetype: Archetype.private_message).select(:id)
        scope.where(topic_id: nil).or(scope.where.not(topic_id: private_message_topic_ids))
      end

      def ensure_private_message_scope!(reviewable, request_context, access:)
        topic = topic_of(reviewable)
        return if topic.blank?

        ToolHelpers.ensure_private_message_scope!(topic, request_context, access:)
      end

      def topic_of(reviewable)
        reviewable.topic || Topic.unscoped.find_by(id: reviewable.topic_id)
      end

      def with_deleted_content(guardian, &block)
        return yield unless guardian.is_staff?

        Post.unscoped { Topic.unscoped { PostAction.unscoped(&block) } }
      end

      def list_filters(arguments)
        status = arguments.fetch("status", "pending")
        if !STATUSES.include?(status)
          raise ToolError, I18n.t("mcp.errors.invalid_reviewable_status")
        end

        type = arguments["type"]
        if type.present? && !Reviewable.valid_filter_type?(type)
          raise ToolError, I18n.t("mcp.errors.invalid_reviewable_type")
        end

        filters = {
          status: status.to_sym,
          topic_id: arguments["topic_id"],
          category_id: arguments["category_id"],
          from_date: parse_time(arguments["from_date"]),
          to_date: parse_time(arguments["to_date"]),
        }
        FILTER_KEYS.each { |key| filters[key.to_sym] = arguments[key] }
        filters.compact
      end

      def parse_time(value)
        return if value.blank?

        Time.zone.iso8601(value)
      rescue ArgumentError
        raise ToolError, I18n.t("mcp.errors.invalid_date")
      end

      def serialize_reviewables(reviewables, guardian, private_messages)
        claimed_topics =
          ReviewableClaimedTopic.claimed_hash(reviewables.map(&:topic_id).compact.uniq)
        Reviewable.preload_author_penalties(reviewables)
        side_loads = {}
        serialized =
          reviewables.map do |reviewable|
            reviewable
              .serializer
              .new(
                reviewable,
                root: nil,
                hash: side_loads,
                scope: guardian,
                claimed_topics:,
                include_private_conversations: private_messages,
              )
              .as_json
          end

        side_loads.each_value { |value| value.uniq! if value.is_a?(Array) }
        [bounded(serialized), bounded(side_loads).deep_symbolize_keys]
      end

      def serialize_reviewable(reviewable, guardian, private_messages)
        reviewables, side_loads = serialize_reviewables([reviewable], guardian, private_messages)
        { reviewable: reviewables.first, **side_loads }
      end

      def bounded(value)
        case value
        when String
          value.first(ToolHelpers::MAX_READ_LENGTH)
        when Array
          value.first(100).map { |item| bounded(item) }
        when Hash
          value.to_h { |key, item| [key, bounded(item)] }
        else
          value
        end
      end

      def find_reviewable!(reviewable_id, user)
        Reviewable.viewable_by(user).find_by(id: reviewable_id) or
          raise ToolError, I18n.t("mcp.errors.reviewable_not_found")
      end

      def find_visible_post!(post_id, guardian)
        post = Post.with_deleted.find_by(id: post_id)
        topic = Topic.with_deleted.find_by(id: post&.topic_id)
        post.association(:topic).target = topic if post && topic

        deleted = post&.deleted_at.present? || topic&.deleted_at.present?
        if post.blank? || topic.blank? || (deleted && !guardian.can_moderate_topic?(topic)) ||
             !guardian.can_see?(post)
          raise ToolError, I18n.t("mcp.errors.post_not_found")
        end

        post
      end

      def available_actions(reviewable, guardian)
        reviewable.actions_for(guardian).bundles.flat_map(&:actions).uniq
      end

      def find_action!(reviewable, guardian, action_id)
        actions = available_actions(reviewable, guardian)
        action = actions.find { |candidate| candidate.id.to_s == action_id }
        action ||= actions.find { |candidate| candidate.server_action.to_s == action_id }
        action or raise ToolError, I18n.t("mcp.errors.reviewable_action_unavailable")
      end

      def action_arguments(reviewable, action, supplied)
        server_action = action.server_action.to_s
        allowed = Array(CORE_ADDITIONAL_FIELDS[server_action])
        allowed += %w[reject_reason send_email] if reviewable.is_a?(ReviewableUser)
        allowed +=
          DiscoursePluginRegistry
            .reviewable_params
            .select { |entry| reviewable.type == entry[:type].to_s.classify }
            .map { |entry| entry[:param].to_s }
        allowed.uniq!

        disallowed = supplied.keys - allowed
        if disallowed.present?
          raise ToolError,
                I18n.t("mcp.errors.reviewable_fields_unavailable", fields: disallowed.join(", "))
        end
        if action.require_reject_reason && supplied["reject_reason"].blank?
          raise ToolError, I18n.t("mcp.errors.reviewable_reject_reason_required")
        end

        result = supplied.symbolize_keys
        result[:send_email] = true if reviewable.is_a?(ReviewableUser) && !result.key?(:send_email)
        result
      end

      def ensure_claim_allows_action!(reviewable, user)
        return if SiteSetting.reviewable_claiming == "disabled" || reviewable.topic_id.blank?

        claimed_by_id = ReviewableClaimedTopic.where(topic_id: reviewable.topic_id).pick(:user_id)
        if SiteSetting.reviewable_claiming == "required" && claimed_by_id.blank?
          raise ToolError, I18n.t("reviewables.must_claim")
        end
        if claimed_by_id && claimed_by_id != user.id
          raise ToolError, I18n.t("reviewables.user_claimed")
        end
      end
    end

    class GetReviewQueueCount
      REQUIRED_SCOPES = [Scopes::MODERATION_READ].freeze
      INPUT_SCHEMA = SchemaDefinition::EMPTY_INPUT
      OUTPUT_SCHEMA =
        SchemaDefinition.object(
          count: SchemaDefinition.integer,
          unit: SchemaDefinition.string,
          status: SchemaDefinition.string,
          scope: SchemaDefinition.string,
        )

      def self.call(arguments:, request_context:)
        ToolHelpers.text_and_structured(
          count!(
            guardian: request_context.guardian,
            private_messages: ModerationSupport.private_messages?(request_context),
          ),
        )
      end

      def self.count!(guardian:, private_messages:)
        ModerationSupport.ensure_queue_access!(guardian)
        scope = Reviewable.list_for(guardian.user)
        scope = ModerationSupport.without_private_messages(scope, private_messages)
        {
          count: scope.count,
          unit: "pending_reviewable_queue_items",
          status: "pending",
          scope: "visible_to_authenticated_user",
        }
      end
    end

    class ListReviewables
      REQUIRED_SCOPES = [Scopes::MODERATION_READ].freeze
      INPUT_SCHEMA =
        SchemaDefinition.object(
          required: [],
          offset: SchemaDefinition.integer(minimum: 0, default: 0),
          status: SchemaDefinition.string(enum: ModerationSupport::STATUSES, default: "pending"),
          type: SchemaDefinition.string(min_length: 1, max_length: 200),
          topic_id: SchemaDefinition.integer(minimum: 1),
          category_id: SchemaDefinition.integer(minimum: 1),
          priority: SchemaDefinition.string(enum: %w[low medium high]),
          username: SchemaDefinition.string(min_length: 1, max_length: 60),
          reviewed_by: SchemaDefinition.string(min_length: 1, max_length: 60),
          claimed_by: SchemaDefinition.string(min_length: 1, max_length: 60),
          flagged_by: SchemaDefinition.string(min_length: 1, max_length: 60),
          from_date: SchemaDefinition.string(format: "date-time"),
          to_date: SchemaDefinition.string(format: "date-time"),
          sort_order: SchemaDefinition.string(enum: %w[score score_asc created_at created_at_asc]),
          score_type: SchemaDefinition.string(min_length: 1, max_length: 200),
        )
      OUTPUT_SCHEMA = SchemaDefinition::OBJECT

      def self.call(arguments:, request_context:)
        ToolHelpers.text_and_structured(
          list!(
            arguments,
            guardian: request_context.guardian,
            private_messages: ModerationSupport.private_messages?(request_context),
          ),
        )
      end

      def self.list!(arguments, guardian:, private_messages:)
        ModerationSupport.ensure_queue_access!(guardian)
        offset = arguments.fetch("offset", 0)
        filters = ModerationSupport.list_filters(arguments)

        ModerationSupport.with_deleted_content(guardian) do
          query = Reviewable.list_for(guardian.user, **filters)
          query = ModerationSupport.without_private_messages(query, private_messages)
          total = query.count
          reviewables = query.limit(ModerationSupport::PER_PAGE).offset(offset).to_a
          rows, side_loads =
            ModerationSupport.serialize_reviewables(reviewables, guardian, private_messages)
          has_more = offset + rows.length < total
          {
            reviewables: rows,
            **side_loads,
            meta: {
              offset:,
              per_page: ModerationSupport::PER_PAGE,
              returned: rows.length,
              total:,
              has_more:,
              next_offset: has_more ? offset + ModerationSupport::PER_PAGE : nil,
              status: filters[:status].to_s,
              scope: "visible_to_authenticated_user",
            },
          }
        end
      end
    end

    class ListReviewableTopics
      REQUIRED_SCOPES = [Scopes::MODERATION_READ].freeze
      INPUT_SCHEMA =
        SchemaDefinition.object(
          required: [],
          offset: SchemaDefinition.integer(minimum: 0, default: 0),
          limit: SchemaDefinition.integer(minimum: 1, maximum: 100, default: 100),
        )
      OUTPUT_SCHEMA =
        SchemaDefinition.object(
          topics: SchemaDefinition.array(items: SchemaDefinition::OBJECT),
          meta: SchemaDefinition::OBJECT,
        )

      def self.call(arguments:, request_context:)
        ToolHelpers.text_and_structured(
          list!(
            guardian: request_context.guardian,
            offset: arguments["offset"],
            limit: arguments["limit"],
            private_messages: ModerationSupport.private_messages?(request_context),
          ),
        )
      end

      def self.list!(guardian:, private_messages:, offset: nil, limit: nil)
        ModerationSupport.ensure_queue_access!(guardian)
        offset ||= 0
        limit ||= 100
        reviewable_scope =
          ModerationSupport
            .without_private_messages(
              Reviewable.viewable_by(guardian.user, preload: false),
              private_messages,
            )
            .pending
            .where("score >= ?", Reviewable.min_score_for_priority)
        visible_topic_ids =
          reviewable_scope.reorder(nil).where.not(topic_id: nil).select(:topic_id).distinct
        topic_scope = Topic.where(id: visible_topic_ids).order(reviewable_score: :desc, id: :desc)
        total = topic_scope.count
        topics = topic_scope.offset(offset).limit(limit).to_a
        topic_ids = topics.map(&:id)
        serialized_stats = topic_ids.index_with { { count: 0, unique_users: 0 } }
        if topic_ids.present?
          visible_reviewable_ids =
            reviewable_scope.reorder(nil).where(topic_id: topic_ids).select(:id)
          ReviewableScore
            .joins(:reviewable)
            .where(reviewable_id: visible_reviewable_ids)
            .group("reviewables.topic_id")
            .pluck(
              "reviewables.topic_id",
              Arel.sql("COUNT(*)"),
              Arel.sql("COUNT(DISTINCT reviewable_scores.user_id)"),
            )
            .each do |topic_id, count, unique_users|
              serialized_stats[topic_id] = { count:, unique_users: }
            end
        end
        claimed_topics = ReviewableClaimedTopic.claimed_hash(topic_ids)
        serialized_topics =
          topics.map do |topic|
            ReviewableTopicSerializer.new(
              topic,
              root: false,
              scope: guardian,
              stats: serialized_stats,
              claimed_topics:,
            ).as_json
          end
        has_more = offset + serialized_topics.length < total

        {
          topics: ModerationSupport.bounded(serialized_topics),
          meta: {
            exhaustive: false,
            offset:,
            limit:,
            returned: serialized_topics.length,
            total:,
            has_more:,
            next_offset: has_more ? offset + serialized_topics.length : nil,
            scope: "pending topics at or above the review priority threshold",
          },
        }
      end
    end

    class GetReviewable
      REQUIRED_SCOPES = [Scopes::MODERATION_READ].freeze
      INPUT_SCHEMA =
        SchemaDefinition.object(
          required: %w[reviewable_id],
          reviewable_id: SchemaDefinition.integer(minimum: 1),
          include_explanation: SchemaDefinition::BOOLEAN,
        )
      OUTPUT_SCHEMA = SchemaDefinition::OBJECT

      def self.call(arguments:, request_context:)
        ToolHelpers.text_and_structured(
          read!(
            arguments.fetch("reviewable_id"),
            guardian: request_context.guardian,
            include_explanation: arguments["include_explanation"],
            private_messages: ModerationSupport.private_messages?(request_context),
          ) do |reviewable|
            ModerationSupport.ensure_private_message_scope!(
              reviewable,
              request_context,
              access: :read,
            )
          end,
        )
      end

      # The block runs each caller's own check on the reviewable before it is serialized.
      def self.read!(reviewable_id, guardian:, private_messages:, include_explanation: false)
        ModerationSupport.ensure_queue_access!(guardian)
        ModerationSupport.with_deleted_content(guardian) do
          reviewable = ModerationSupport.find_reviewable!(reviewable_id, guardian.user)
          yield reviewable if block_given?
          if !private_messages && ModerationSupport.topic_of(reviewable)&.private_message?
            raise ToolError, I18n.t("mcp.errors.reviewable_not_found")
          end
          result = ModerationSupport.serialize_reviewable(reviewable, guardian, private_messages)
          result[:explanation] = reviewable.explain_score if include_explanation
          ModerationSupport.bounded(result)
        end
      end
    end

    class GetUserModerationSummary
      REQUIRED_SCOPES = [Scopes::MODERATION_READ].freeze
      INPUT_SCHEMA =
        SchemaDefinition.object(username: SchemaDefinition.string(min_length: 1, max_length: 60))
      OUTPUT_SCHEMA =
        SchemaDefinition.object(
          username: SchemaDefinition.string,
          deleted_posts: SchemaDefinition.integer,
          flags_received: SchemaDefinition.integer,
          flags_given: SchemaDefinition.integer,
          silencings: SchemaDefinition.integer,
          suspensions: SchemaDefinition.integer,
          warnings_received: SchemaDefinition.integer,
          rejected_posts: SchemaDefinition.integer,
        )

      def self.call(arguments:, request_context:)
        ToolHelpers.text_and_structured(
          read!(arguments.fetch("username"), guardian: request_context.guardian),
        )
      end

      def self.read!(username, guardian:)
        user = User.find_by_username(username)
        raise ToolError, I18n.t("mcp.errors.user_not_found") if user.blank?

        guardian.ensure_can_see_staff_info!(user)
        {
          username: user.username,
          deleted_posts: user.number_of_deleted_posts,
          flags_received: user.number_of_flags,
          flags_given: user.number_of_flags_given,
          silencings: user.number_of_silencings,
          suspensions: user.number_of_suspensions,
          warnings_received: user.warnings_received_count,
          rejected_posts: user.number_of_rejected_posts,
        }
      end
    end

    class GetPostRevision
      REQUIRED_SCOPES = [Scopes::MODERATION_READ].freeze
      INPUT_SCHEMA =
        SchemaDefinition.object(
          required: %w[post_id],
          post_id: SchemaDefinition.integer(minimum: 1),
          revision: {
            oneOf: [{ const: "latest" }, SchemaDefinition.integer(minimum: 2)],
            default: "latest",
          },
        )
      OUTPUT_SCHEMA = SchemaDefinition::OBJECT

      def self.call(arguments:, request_context:)
        ToolHelpers.text_and_structured(
          read!(
            arguments.fetch("post_id"),
            guardian: request_context.guardian,
            private_messages: ModerationSupport.private_messages?(request_context),
            revision: arguments["revision"],
          ) do |post|
            ToolHelpers.ensure_private_message_scope!(post.topic, request_context, access: :read)
          end,
        )
      end

      # The block runs each caller's own check on the post before its revision loads.
      def self.read!(post_id, guardian:, private_messages:, revision: nil)
        ModerationSupport.ensure_queue_access!(guardian)
        post = ModerationSupport.find_visible_post!(post_id, guardian)
        yield post if block_given?
        if !private_messages && post.topic.private_message?
          raise ToolError, I18n.t("mcp.errors.post_not_found")
        end

        finder = PostRevision.where(post_id: post.id)
        finder = finder.where(hidden: false) if !guardian.can_view_hidden_post_revisions?
        requested_revision = revision || "latest"
        post_revision =
          if requested_revision == "latest"
            finder.order(:number).last
          else
            finder.find_by(number: requested_revision)
          end
        raise ToolError, I18n.t("mcp.errors.post_revision_not_found") if post_revision.blank?

        post_revision.post = post
        guardian.ensure_can_see!(post_revision)
        result =
          PostRevisionSerializer
            .new(post_revision, root: false, scope: guardian)
            .as_json
            .deep_symbolize_keys
        ModerationSupport.bounded(result)
      end
    end

    class PerformReviewableAction
      REQUIRED_SCOPES = [Scopes::MODERATION_WRITE].freeze
      INPUT_SCHEMA =
        SchemaDefinition.object(
          required: %w[reviewable_id action_id confirm],
          reviewable_id: SchemaDefinition.integer(minimum: 1),
          action_id: SchemaDefinition.string(min_length: 1, max_length: 200),
          expected_version: SchemaDefinition.integer(minimum: 0),
          additional_fields: {
            type: "object",
            maxProperties: 20,
            propertyNames: {
              pattern: "^[a-z0-9_]+$",
            },
            additionalProperties: {
              oneOf: [
                SchemaDefinition.string(max_length: 2_000),
                SchemaDefinition::BOOLEAN,
                SchemaDefinition.integer,
                { type: "number" },
              ],
            },
          },
          confirm: {
            const: true,
          },
        )
      OUTPUT_SCHEMA = SchemaDefinition::OBJECT

      def self.call(arguments:, request_context:)
        ToolHelpers.text_and_structured(
          perform!(arguments, guardian: request_context.guardian) do |reviewable|
            ModerationSupport.ensure_private_message_scope!(
              reviewable,
              request_context,
              access: :read,
            )
            ModerationSupport.ensure_private_message_scope!(
              reviewable,
              request_context,
              access: :write,
            )
          end,
        )
      end

      def self.perform!(
        arguments,
        guardian:,
        actor: guardian.user,
        require_confirmation: true,
        private_messages: true,
        exclude_types: [],
        decision_automation: nil,
        note: nil,
        enforce_claim: true,
        send_rejection_email: true
      )
        ModerationSupport.ensure_queue_access!(guardian)
        if require_confirmation && arguments["confirm"] != true
          raise ToolError, I18n.t("mcp.errors.reviewable_confirmation_required")
        end
        reviewable =
          ModerationSupport.find_reviewable!(arguments.fetch("reviewable_id"), guardian.user)
        if exclude_types.include?(reviewable.type)
          raise ToolError, I18n.t("mcp.errors.reviewable_not_found")
        end
        yield reviewable if block_given?
        if !private_messages && ModerationSupport.topic_of(reviewable)&.private_message?
          raise ToolError, I18n.t("mcp.errors.reviewable_not_found")
        end
        ModerationSupport.ensure_claim_allows_action!(reviewable, guardian.user) if enforce_claim
        action = ModerationSupport.find_action!(reviewable, guardian, arguments.fetch("action_id"))
        if arguments.key?("expected_version") && arguments["expected_version"] != reviewable.version
          raise ToolError, I18n.t("mcp.errors.reviewable_conflict")
        end
        additional_fields = arguments.fetch("additional_fields", {})
        if note.present? && action.require_reject_reason &&
             additional_fields["reject_reason"].blank?
          additional_fields = additional_fields.merge("reject_reason" => note)
        end
        if !send_rejection_email && reviewable.is_a?(ReviewableUser) &&
             %w[delete_user delete_user_block].include?(action.server_action.to_s) &&
             !additional_fields.key?("send_email")
          additional_fields = additional_fields.merge("send_email" => false)
        end
        action_arguments =
          ModerationSupport.action_arguments(reviewable, action, additional_fields).merge(
            version: reviewable.version,
            guardian:,
          )
        action_arguments[:decision_automation] = decision_automation if decision_automation

        result =
          reviewable.perform(actor, action.server_action.to_sym, action_arguments) do
            if note.present?
              reviewable_note = reviewable.reviewable_notes.build(user: actor, content: note)
              if !reviewable_note.save
                raise ToolError,
                      reviewable_note.errors.full_messages.join(", ").presence ||
                        I18n.t("mcp.errors.reviewable_action_failed")
              end
            end
          end
        if !result.success?
          raise ToolError,
                result.errors&.full_messages&.join(", ").presence ||
                  I18n.t("mcp.errors.reviewable_action_failed")
        end

        serialized =
          ReviewablePerformResultSerializer.new(result, root: false, scope: guardian).as_json
        ModerationSupport
          .bounded(serialized)
          .deep_symbolize_keys
          .merge(reviewable_id: reviewable.id)
      rescue Reviewable::InvalidAction
        raise ToolError, I18n.t("mcp.errors.reviewable_action_unavailable")
      rescue Reviewable::UpdateConflict
        raise ToolError, I18n.t("mcp.errors.reviewable_conflict")
      end
    end
  end
end
