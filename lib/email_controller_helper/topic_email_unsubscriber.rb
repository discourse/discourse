# frozen_string_literal: true

module EmailControllerHelper
  class TopicEmailUnsubscriber < BaseEmailUnsubscriber
    def prepare_unsubscribe_options(controller)
      super(controller)

      return if topic.blank? || !key_owner.guardian.can_see?(topic)

      controller.instance_variable_set(:@topic, topic)
      controller.instance_variable_set(:@unwatch_topic, watching_topic? && !mailing_list_email?)

      controller.instance_variable_set(:@watching_category, watching_category?)

      watched_tag_ids = watched_tags.pluck(:tag_id)
      visible_tags = topic.visible_tags(key_owner.guardian)
      controller.instance_variable_set(
        :@watched_tag_names,
        visible_tags.select { |tag| watched_tag_ids.include?(tag.id) }.map(&:name).sort,
      )
    end

    def unsubscribe(params)
      updated = super(params)

      return updated if topic.nil?

      if params[:mute_topic] || params[:unwatch_topic]
        level = params[:mute_topic] ? :muted : :tracking
        TopicUser.change(
          key_owner.id,
          topic.id,
          notification_level: TopicUser.notification_levels[level],
        )

        updated = true
      end

      if params[:unwatch_category] && topic.category_id
        TopicUser
          .joins(:topic)
          .where(user: key_owner, notification_level: TopicUser.notification_levels[:watching])
          .where(topics: { category_id: topic.category_id })
          .update_all(notification_level: TopicUser.notification_levels[:tracking])

        CategoryUser.where(
          user_id: key_owner.id,
          category_id: topic.category_id,
          notification_level: CategoryUser.watching_levels,
        ).destroy_all

        updated = true
      end

      if params[:unwatch_tags]
        watched_tags.destroy_all
        TagUser.auto_watch(user_id: key_owner.id)

        updated = true
      end

      updated
    end

    def one_click_params
      {
        unwatch_topic: watching_topic?,
        mute_topic: !watching_topic? && !mailing_list_email?,
        unwatch_category: watching_category?,
        unwatch_tags: watched_tags.exists?,
        disable_mailing_list: mailing_list_email?,
      }
    end

    private

    def topic
      @topic ||=
        unsubscribe_key.associated_topic || Topic.with_deleted.find_by(id: unsubscribe_key.topic_id)
    end

    def mailing_list_email?
      key_owner.user_option.mailing_list_mode && !topic&.private_message?
    end

    def watching_category?
      CategoryUser.exists?(
        user: key_owner,
        category_id: topic&.category_id,
        notification_level: CategoryUser.watching_levels,
      )
    end

    def watched_tags
      TagUser.where(
        user: key_owner,
        tag_id: topic&.tag_ids,
        notification_level: TagUser.notification_levels.values_at(:watching, :watching_first_post),
      )
    end

    def watching_topic?
      TopicUser.watching(topic&.id).exists?(user: key_owner)
    end
  end
end
