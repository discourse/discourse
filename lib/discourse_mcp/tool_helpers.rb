# frozen_string_literal: true

module DiscourseMcp
  module ToolHelpers
    MAX_READ_LENGTH = 50_000
    PRIVATE_MESSAGE_DRAFT_ACTION = "privateMessage"

    module_function

    def text_and_structured(value)
      {
        content: [{ type: "text", text: JSON.generate(value) }],
        structuredContent: value,
        isError: false,
      }
    end

    def post_json(post)
      {
        id: post.id,
        topic_id: post.topic_id,
        post_number: post.post_number,
        username: post.username,
        raw: post.raw,
        created_at: post.created_at.iso8601,
        updated_at: post.updated_at.iso8601,
        url: post.full_url,
      }
    end

    def topic_plugin_data(topics, request_context)
      DiscoursePluginRegistry.apply_modifier(:mcp_topic_plugin_data, {}, topics, request_context)
    end

    def topic_json(topic, guardian, visible_tag_ids: nil)
      visible_tag_ids ||= self.visible_tag_ids([topic], guardian)

      {
        id: topic.id,
        title: topic.title,
        slug: topic.slug,
        category_id: topic.category_id,
        tags: topic.tags.select { |tag| visible_tag_ids.include?(tag.id) }.map(&:name),
        posts_count: topic.posts_count,
        created_at: topic.created_at.iso8601,
        last_posted_at: topic.last_posted_at&.iso8601,
        closed: topic.closed,
        archived: topic.archived,
        url: topic.url,
      }
    end

    def discovery_topic_json(topic, visible_tag_ids)
      posters = topic.posters || topic.posters_summary
      latest_poster = posters.find { |poster| poster.extras.to_s.split.include?("latest") }

      {
        id: topic.id,
        slug: topic.slug,
        title: topic.title,
        category_id: topic.category_id,
        tags: topic.tags.select { |tag| visible_tag_ids.include?(tag.id) }.map(&:name),
        created_at: topic.created_at.iso8601,
        last_posted_at: topic.last_posted_at&.iso8601,
        bumped_at: topic.bumped_at&.iso8601,
        posts_count: topic.posts_count,
        reply_count: topic.reply_count,
        views: topic.views,
        like_count: topic.like_count,
        posters_count: topic.participant_count,
        closed: topic.closed,
        archived: topic.archived,
        pinned: PinnedCheck.pinned?(topic, topic.user_data),
        visible: topic.visible,
        last_poster_username: latest_poster&.user&.username,
        posters:
          posters.map do |poster|
            {
              user_id: poster.user&.id,
              username: poster.user&.username,
              description: poster.description,
            }
          end,
      }
    end

    def evidence_post_json(post, excerpt: nil, include_raw: false)
      user = post.user
      topic = post.topic
      result = {
        id: post.id,
        topic_id: post.topic_id,
        post_number: post.post_number,
        post_type: post.post_type,
        username: user&.username,
        user_id: post.user_id,
        name: SiteSetting.enable_names? ? user&.name : nil,
        created_at: post.created_at.iso8601,
        updated_at: post.updated_at.iso8601,
        excerpt: excerpt,
        reply_to_post_number: post.reply_to_post_number,
        reply_count: post.reply_count,
        like_count: post.like_count,
        category_id: topic&.category_id,
        topic_slug: topic&.slug,
        topic_title: topic&.title,
        staff: user&.staff?,
        moderator: user&.moderator?,
        admin: user&.admin?,
        hidden: post.hidden,
        deleted_at: post.deleted_at&.iso8601,
      }

      if include_raw
        result[:raw] = post.raw.to_s.first(MAX_READ_LENGTH)
        result[:truncated] = post.raw.to_s.length > MAX_READ_LENGTH
      end

      %i[accepted_answer topic_accepted_answer].each do |field|
        result[field] = post.public_send(field) if post.respond_to?(field)
      end
      result
    end

    def visible_tag_ids(topics, guardian)
      DiscourseTagging.visible_tag_ids(topics.flat_map(&:tags), guardian)
    end

    def post_excerpt(post, guardian)
      cooked = ContentLocalization.translated_post_cooked(post, guardian)
      cooked ? Post.excerpt(cooked, nil, post:) : post.excerpt
    end

    def visible_user!(username, guardian)
      user = User.find_by_username(username)
      if user.blank? || !guardian.can_see_profile?(user)
        raise DiscourseMcp::ToolError, I18n.t("mcp.errors.user_not_found")
      end

      user
    end

    def visible_post!(post_id, request_context, access: :read)
      post =
        find_visible_post!(
          { id: post_id },
          guardian: request_context.guardian,
          include_deleted: true,
        )
      ensure_private_message_scope!(post.topic, request_context, access:)
      post
    end

    def find_visible_post!(attributes, guardian:, include_deleted: false)
      posts = include_deleted ? Post.with_deleted : Post.all
      topics = include_deleted ? Topic.with_deleted : Topic.all
      post = posts.find_by(attributes)
      topic = topics.find_by(id: post&.topic_id)
      post.association(:topic).target = topic if post && topic
      if post.blank? || topic.blank? || !guardian.can_see?(topic) || !guardian.can_see?(post)
        raise DiscourseMcp::ToolError, I18n.t("mcp.errors.post_not_found")
      end

      post
    end

    def find_visible_topic!(id, guardian:, include_deleted: false)
      topics = include_deleted ? Topic.with_deleted : Topic.all
      topic = topics.find_by(id:)
      if topic.blank? || !guardian.can_see?(topic)
        raise DiscourseMcp::ToolError, I18n.t("mcp.errors.topic_not_found")
      end
      topic
    end

    def ensure_private_message_scope!(topic, request_context, access:)
      return unless topic.private_message?

      request_context.ensure_scopes!("mcp:private-messages:#{access}")
    end

    def ensure_private_message_draft_scope!(
      draft_key,
      request_context,
      access:,
      action: nil,
      archetype: nil
    )
      topic_id = draft_key.match(/\Atopic_(\d+)\z/)&.captures&.first
      private_message_draft =
        draft_key.start_with?(Draft::NEW_PRIVATE_MESSAGE) ||
          action == PRIVATE_MESSAGE_DRAFT_ACTION || archetype == Archetype.private_message ||
          (
            topic_id &&
              Topic.with_deleted.exists?(id: topic_id.to_i, archetype: Archetype.private_message)
          )
      return if !private_message_draft

      request_context.ensure_scopes!("mcp:private-messages:#{access}")
    end

    def ensure_private_message_stored_draft_scope!(draft, request_context, access:)
      return if draft.blank?

      ensure_private_message_draft_scope!(
        draft.draft_key,
        request_context,
        access:,
        action: draft_action(draft),
        archetype: draft_archetype(draft),
      )
    end

    def draft_action(draft)
      data = draft&.parsed_data
      data["action"] if data.is_a?(Hash)
    end

    def draft_archetype(draft)
      data = draft&.parsed_data
      data["archetypeId"] if data.is_a?(Hash)
    end

    def ensure_current_author!(arguments, user)
      requested_author = arguments["author_username"]
      return if requested_author.blank? || requested_author.casecmp?(user.username)

      raise ToolError, I18n.t("mcp.errors.author_must_match", username: user.username)
    end

    # The checks for the first post of a user (fast typing, silence words,
    # silence regex) stay off, as for an API request: a tool call has no
    # typing time.
    def submit_post!(user, **options)
      result = NewPostManager.new(user, options.with_indifferent_access).perform

      if result.failed? || (result.post.nil? && !queued?(result))
        raise ToolError,
              result.errors.full_messages.flatten.to_sentence.presence ||
                I18n.t("mcp.errors.post_not_created")
      end

      result
    end

    def queued?(submission)
      submission.action == :enqueued
    end

    def author_fields(arguments, user)
      requested_author = arguments["author_username"]

      {
        username: user.username,
        requested_author:,
        author_applied: requested_author.present? ? user.username.casecmp?(requested_author) : nil,
      }
    end

    def user_post_json(action)
      {
        id: action.post_id || action.id,
        topic_id: action.topic_id,
        post_number: action.post_number,
        slug: Slug.for(action.title),
        title: action.title,
        created_at: action.created_at&.iso8601,
        excerpt:
          (
            if action.cooked.present?
              PrettyText.excerpt(action.cooked, 300, keep_emoji_images: true)
            else
              nil
            end
          ),
        category_id: action.category_id,
      }
    end
  end
end
