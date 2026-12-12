# frozen_string_literal: true

TopicStatusUpdater =
  Struct.new(:topic, :user) do
    def self.set_closed(
      topic:,
      guardian:,
      closed:,
      actor: guardian.user,
      message: nil,
      audit_and_archive: true
    )
      raise Discourse::InvalidParameters.new(:closed) if [true, false].exclude?(closed)

      with_current_topic(topic, guardian) do
        yield topic if block_given?
        guardian.ensure_can_close_topic!(topic)
        if audit_and_archive
          topic.update_status("closed", closed, actor, message:) if topic.closed != closed
        else
          new(topic, actor).update!("closed", closed, message:)
        end
      end
    end

    def self.set_pin(topic:, guardian:, mode:)
      with_current_topic(topic, guardian) do
        yield topic if block_given?
        ensure_can_pin!(topic, guardian:, mode:)

        topic.update_status(
          mode == "global" ? "pinned_globally" : "pinned",
          mode != "unpin",
          guardian.user,
        )
      end
    end

    def self.ensure_can_pin!(topic, guardian:, mode:)
      raise Discourse::InvalidParameters.new(:mode) if %w[category global unpin].exclude?(mode)

      if mode == "global"
        guardian.ensure_can_moderate!(topic)
      else
        guardian.ensure_can_pin_unpin_topic!(topic)
      end
    end

    def self.with_current_topic(topic, guardian)
      PostCreator.with_topic_lock(topic.id) do
        Topic.transaction(requires_new: true) do
          begin
            topic.lock!
          rescue ActiveRecord::RecordNotFound
            raise Discourse::NotFound
          end
          raise Discourse::NotFound if topic.trashed? || !guardian.can_see?(topic)

          yield
          topic.reload
        end
      end
    end
    private_class_method :with_current_topic

    def update!(status, enabled, opts = {})
      status = Status.new(status, enabled)
      previous_pin = topic.slice(:pinned_at, :pinned_globally, :pinned_until) if status.pinned? ||
        status.pinned_globally?

      @topic_timer = topic.public_topic_timer

      PostCreator.with_topic_lock(topic.id) do
        Topic.transaction(requires_new: true) do
          updated = change(status, opts)
          create_moderator_post_for(status, opts) if updated

          changed = previous_pin ? previous_pin != topic.slice(*previous_pin.keys) : updated
          event_status = status.name
          if previous_pin && status.disabled?
            event_status = previous_pin["pinned_globally"] ? "pinned_globally" : "pinned"
          end

          if changed
            DiscourseEvent.trigger(
              :topic_status_updated,
              topic,
              event_status,
              status.enabled?,
              acting_user: user,
            )
          end

          updated
        end
      end
    end

    private

    def change(status, opts = {})
      result = true

      if status.pinned? || status.pinned_globally?
        topic.update_pinned(status.enabled?, status.pinned_globally?, opts[:until])
      elsif status.autoclosed?
        rc = Topic.where(id: topic.id, closed: !status.enabled?).update_all(closed: status.enabled?)
        topic.closed = status.enabled?
        result = false if rc == 0
      else
        rc =
          Topic.where(:id => topic.id, status.name => !status.enabled).update_all(
            status.name => status.enabled?,
          )

        topic.public_send("#{status.name}=", status.enabled?)
        result = false if rc == 0
      end

      DiscourseEvent.trigger(:topic_closed, topic, :manually) if status.manually_closing_topic?
      DiscourseEvent.trigger(:topic_closed, topic, :automatically) if status.auto_closing_topic?

      if status.visible? && status.disabled?
        UserProfile.remove_featured_topic_from_all_profiles(topic)
      end

      if status.visible? && status.enabled? && topic.first_post_hidden?
        topic.update_excerpt(nil)
        topic.localizations.update_all(excerpt: nil)
      end

      if status.visible? && result
        topic.update_category_topic_count_by(status.enabled? ? 1 : -1)
        UserStatCountUpdater.public_send(
          status.enabled? ? :increment! : :decrement!,
          topic.first_post,
        )

        # Notify tracking state when topic visibility changes
        # This handles the case where a topic is hidden due to flagging
        # or made visible again after review
        if SiteSetting.experimental_topic_category_change_notification
          if status.enabled?
            TopicTrackingState.publish_recover(topic)
          else
            TopicTrackingState.publish_delete(topic)
          end
        end
      end

      if status.visible?
        topic.update(
          visibility_reason_id: opts[:visibility_reason_id] || Topic.visibility_reasons[:unknown],
        )
      end

      if @topic_timer
        reason = status.autoclosed? ? :completed : :cancelled
        if status.closing_topic?
          topic.delete_topic_timer(TopicTimer.types[:close], by_user: user, reason: reason)
          topic.delete_topic_timer(TopicTimer.types[:silent_close], by_user: user, reason: reason)
        elsif status.opening_topic?
          topic.delete_topic_timer(TopicTimer.types[:open], by_user: user, reason: reason)
          topic.inherit_auto_close_from_category
        end
      end

      # remove featured topics if we close/archive/make them invisible. Previously we used
      # to run the whole featuring logic but that could be very slow and have concurrency
      # errors on large sites with many autocloses and topics being created.
      if (status.enabled? && (status.autoclosed? || status.closed? || status.archived?)) ||
           (status.disabled? && status.visible?)
        CategoryFeaturedTopic.where(topic_id: topic.id).delete_all
      end

      TopicHotScore.where(topic_id: topic.id).delete_all if status.visible? && status.disabled?

      result
    end

    def create_moderator_post_for(status, opts)
      message = opts[:message]
      topic.add_moderator_post(user, message || message_for(status), options_for(status, opts))
      topic.reload
    end

    def message_for(status)
      if status.autoclosed?
        locale_key = status.locale_key.dup
        locale_key << "_lastpost" if @topic_timer&.based_on_last_post
        message_for_autoclosed(locale_key)
      end
    end

    def message_for_autoclosed(locale_key)
      num_minutes =
        if @topic_timer&.based_on_last_post
          (@topic_timer.duration_minutes || 0).minutes.to_i
        elsif @topic_timer&.created_at
          Time.zone.now - @topic_timer.created_at
        else
          Time.zone.now - topic.created_at
        end

      # all of the results above are in seconds, this brings them
      # back to the actual minutes integer
      num_minutes = (num_minutes / 1.minute).round

      if num_minutes.minutes >= 2.days
        I18n.t("#{locale_key}_days", count: (num_minutes.minutes / 1.day).round)
      else
        num_hours = (num_minutes.minutes / 1.hour).round
        if num_hours >= 2
          I18n.t("#{locale_key}_hours", count: num_hours)
        else
          I18n.t("#{locale_key}_minutes", count: num_minutes)
        end
      end
    end

    def options_for(status, opts = {})
      {
        bump: status.opening_topic?,
        post_type: Post.types[:small_action],
        silent: opts[:silent],
        action_code: status.action_code,
      }
    end

    Status =
      Struct.new(:name, :enabled) do
        %w[pinned_globally pinned autoclosed closed visible archived].each do |status|
          define_method("#{status}?") { name == status }
        end

        def enabled?
          enabled
        end

        def disabled?
          !enabled?
        end

        def action_code
          "#{name}.#{enabled? ? "enabled" : "disabled"}"
        end

        def locale_key
          "topic_statuses.#{action_code.tr(".", "_")}"
        end

        def opening_topic?
          (closed? || autoclosed?) && disabled?
        end

        def closing_topic?
          (closed? || autoclosed?) && enabled?
        end

        def auto_closing_topic?
          autoclosed? && enabled?
        end

        def manually_closing_topic?
          closed? && enabled?
        end
      end
  end
