# frozen_string_literal: true

module DiscourseChatIntegration
  class ChatIntegrationReferencePost
    class StandaloneTopic
      def id
        nil
      end

      def title
        SiteSetting.title
      end

      def category
        nil
      end

      def tags
        []
      end

      def posts
        []
      end

      def url
        Discourse.base_url
      end

      def highest_post_number
        0
      end

      def custom_fields
        {}
      end
    end

    def initialize(user:, topic: nil, kind:, raw: nil, context: {})
      @user = user
      @topic = topic || StandaloneTopic.new
      @kind = kind
      @raw = raw if raw.present?
      @context = context
      @created_at = Time.current
    end

    def id
      @topic.posts.empty? ? @topic.id : @topic.posts.first.id
    end

    def user
      @user
    end

    def topic
      @topic
    end

    def full_url
      @topic.posts.empty? ? @topic.url : @topic.posts.first.full_url
    end

    def excerpt(maxlength = nil, options = {})
      cook_user_id =
        if @kind == DiscourseAutomation::Triggers::TOPIC_TAGS_CHANGED
          DiscourseChatIntegration::Manager.guardian.user&.id
        else
          user.id
        end
      cooked = PrettyText.cook(raw, { user_id: cook_user_id })
      maxlength ||= SiteSetting.post_excerpt_maxlength
      PrettyText.excerpt(cooked, maxlength, options)
    end

    def is_first_post?
      topic.try(:highest_post_number) == 0
    end

    def created_at
      @created_at
    end

    def raw
      if @raw.nil? && @kind == DiscourseAutomation::Triggers::TOPIC_TAGS_CHANGED
        guardian = DiscourseChatIntegration::Manager.guardian
        visible_names =
          lambda do |tag_list|
            next [] if tag_list.blank?

            visible =
              DiscourseTagging
                .visible_tags(guardian)
                .where_name(tag_list)
                .pluck(:name)
                .index_by(&:downcase)
            tag_list.filter_map { |name| visible[name.downcase] }
          end
        tag_list_to_raw = ->(tag_list) do
          HashtagAutocompleteService.new(guardian).hashtags_for("tag", tag_list.sort).join(", ")
        end

        added_tags = visible_names.call(@context["added_tags"])
        removed_tags = visible_names.call(@context["removed_tags"])

        @raw =
          if added_tags.present? && removed_tags.present?
            I18n.t(
              "chat_integration.topic_tag_changed.added_and_removed",
              added: tag_list_to_raw.call(added_tags),
              removed: tag_list_to_raw.call(removed_tags),
            )
          elsif added_tags.present?
            I18n.t(
              "chat_integration.topic_tag_changed.added",
              added: tag_list_to_raw.call(added_tags),
            )
          elsif removed_tags.present?
            I18n.t(
              "chat_integration.topic_tag_changed.removed",
              removed: tag_list_to_raw.call(removed_tags),
            )
          end
      end
      @raw
    end
  end
end
