# frozen_string_literal: true

module DiscourseEvents
  module Events
    class Event::CreateSuccessorTopic
      include Service::Base

      CONTINUATION_PREFIX_TOPIC_CUSTOM_FIELD = "discourse_post_event_recurring_continuation_prefix"
      RENDERING_USER_ID_TOPIC_CUSTOM_FIELD = "discourse_post_event_recurring_rendering_user_id"
      GENERATED_LENGTH_OVERHEAD_TOPIC_CUSTOM_FIELD =
        "discourse_post_event_recurring_generated_length_overhead"

      params do
        attribute :event_date_id, :integer
        validates :event_date_id, presence: true
      end

      model :event_date
      model :event
      policy :rollover_allowed

      try do
        step :prepare_rollover

        transaction do
          step :archive_occurrence
          step :create_successor
          step :copy_successor_invitees
        end
      end

      def self.rollover_allowed?(event)
        source_post = event.post
        source_topic = source_post&.topic
        author = source_post&.user

        return false if source_post.nil? || source_topic.nil? || author.nil?

        # The system Guardian must not publish successor topics attributed to
        # inactive or staged accounts.
        return false if !author.active? || author.staged?

        return false if source_topic.archetype != Archetype.default
        return false if source_topic.shared_draft?
        return false if source_post.hidden? || source_post.deleted_at.present?
        return false if !source_topic.visible? || source_topic.deleted_at.present?
        return false if !author.guardian.can_see?(source_topic)

        # Establishing recurrence authorizes its scheduled successors. A later
        # category ACL change may prevent new manual topics without cancelling
        # the existing series, so do not re-check topic-create permission here.
        if author && (author.suspended? || SpamRule::AutoSilence.prevent_posting?(author))
          return false
        end

        # The human responsible for the current raw must also be eligible
        # for automated republication, independently of displayed authorship.
        rendering_user_id = current_human_rendering_user_id(source_post, source_topic)

        if rendering_user_id && rendering_user_id != author.id
          rendering_user = User.find_by(id: rendering_user_id)

          return false if rendering_user.nil?
          # Deactivation of a delegated editor does not revoke an
          # established recurrence, but staged accounts and explicit
          # posting restrictions must not permit automated republication.
          return false if rendering_user.staged?

          if rendering_user.suspended? || SpamRule::AutoSilence.prevent_posting?(rendering_user)
            return false
          end
        end

        true
      end

      def self.current_human_rendering_user_id(source_post, source_topic)
        persisted_rendering_user_id = source_post.rendering_user_id

        if persisted_rendering_user_id.present? &&
             persisted_rendering_user_id != Discourse::SYSTEM_USER_ID
          return persisted_rendering_user_id
        end

        raw_revision_user_id =
          source_post
            .post_revisions
            .order(number: :desc)
            .detect do |revision|
              revision.user_id != Discourse::SYSTEM_USER_ID && revision.modifications.key?("raw")
            end
            &.user_id

        stored_rendering_user_id =
          source_topic.custom_fields[RENDERING_USER_ID_TOPIC_CUSTOM_FIELD].presence&.to_i

        [raw_revision_user_id, stored_rendering_user_id, source_post.user_id].find do |user_id|
          user_id.present? && user_id != Discourse::SYSTEM_USER_ID
        end
      end

      # Use the actual Event parser so examples inside code fences do not
      # count as Events introduced by an editor.

      private

      def fetch_event_date(params:)
        EventDate.find_by(id: params.event_date_id)
      end

      def fetch_event(event_date:)
        event_date.event
      end

      def rollover_allowed(event:)
        self.class.rollover_allowed?(event)
      end

      def prepare_rollover(event_date:, event:)
        context[:original_title] = topic.title
        context[:original_raw] = post.raw
        context[:rendering_user_id] = current_raw_editor_id
        context[:rewriter] = BbcodeRewriter.new(
          context[:original_raw],
          tag: "event",
          selector: "div.discourse-post-event",
          cook_options: {
            topic_id: post.topic_id,
            user_id: context[:rendering_user_id],
          },
        )
        # Archived host references must resolve against their persisted
        # identities, not usernames that may have been renamed or deleted.
        # Suspended hosts remain linked to the historical Event.
        context[:archived_hostnames] = event.hosts.map(&:username)
        # A successor is a new Event and must independently validate hosts.
        context[:successor_hostnames] = eligible_successor_hostnames
        context[:invitees] = snapshot_invitees
        context[:successor_post] = nil
        context[:recurrence_anchor] = event.recurrence_anchor_starts_at
        # Skip missed occurrences when the rollover job runs late.
        next_from = [event_date.starts_at + 1.second, Time.current].max
        context[:next_occurrence] = event.calculate_next_occurrence_from(next_from)
      end

      def current_raw_editor_id
        self.class.current_human_rendering_user_id(post, topic) || post.user_id
      end

      def archive_occurrence(
        event_date:,
        event:,
        rewriter:,
        original_title:,
        archived_hostnames:,
        original_raw:,
        rendering_user_id:
      )
        topic.acting_user = Discourse.system_user

        archived_start = format_date(event_date.starts_at)
        archived_end = formatted_end(event_date.ends_at, starts_at: event_date.starts_at)

        preserve_series = event.original_starts_at < event_date.starts_at

        archived_attributes =
          if preserve_series
            # Keep the native recurrence definition for a topic that
            # previously represented multiple calendar occurrences.
            { "recurrenceUntil" => event_date.starts_at.iso8601(6) }
          else
            {
              "start" => archived_start,
              "end" => archived_end,
              "recurrence" => nil,
              "recurrence-until" => nil,
              "recurrenceUntil" => nil,
            }
          end

        archived_raw =
          rewriter.rewrite(
            archived_attributes.merge("hosts" => archived_hostnames.presence&.join(",")),
          )

        # Persist the archival schedule without rescheduling completed
        # EventDates or resetting attendance through post-edit callbacks.
        if preserve_series
          Event.where(id: event.id).update_all(recurrence_until: event_date.starts_at)
        else
          archived_starts_at =
            event.all_day ? Date.iso8601(archived_start).to_time(:utc) : event_date.starts_at

          archived_ends_at =
            if event.original_ends_at && event_date.ends_at
              if event.all_day
                Date.iso8601(archived_end).to_time(:utc).end_of_day
              else
                event_date.ends_at
              end
            end

          Event.where(id: event.id).update_all(
            original_starts_at: archived_starts_at,
            original_ends_at: archived_ends_at,
            recurrence: nil,
            recurrence_until: nil,
          )
        end

        post.association(:event).reset
        generated_length_overhead =
          topic.custom_fields[GENERATED_LENGTH_OVERHEAD_TOPIC_CUSTOM_FIELD].to_i
        archival_generated_length_overhead = [
          generated_length_overhead + archived_raw.length - original_raw.length,
          0,
        ].max
        base_suffix = archived_title_suffix(event_date)
        max_title_attempts = 5

        max_title_attempts.times do |attempt|
          # A failed PostRevisor transaction rolls back persisted changes but
          # may leave the Ruby objects changed. Reload before retrying.
          if attempt.positive?
            post.reload
            post.association(:event).reset
          end

          archive_title =
            topic.title_with_disambiguating_suffix(original_title, base_suffix, attempt:)
          revisor = PostRevisor.new(post)
          post.event_rollover_validation_actor = Discourse.system_user
          post.system_generated_post_length_overhead = archival_generated_length_overhead
          post.system_generated_post_length_overhead_actor = Discourse.system_user

          begin
            # A failed title revision must not leave a partial post edit
            # inside the surrounding rollover transaction.
            revised = false
            Post.transaction(requires_new: true) do
              revised =
                revisor.revise!(
                  post.user,
                  { raw: archived_raw, title: archive_title },
                  expected_raw: original_raw,
                  bypass_bump: true,
                  bypass_rate_limiter: true,
                  bypass_slow_mode: true,
                  silent: true,
                  skip_post_alert: true,
                  rendering_user_id: rendering_user_id,
                )
              raise ActiveRecord::Rollback unless revised
            end
          ensure
            post.event_rollover_validation_actor = nil
            post.system_generated_post_length_overhead = nil
            post.system_generated_post_length_overhead_actor = nil
          end

          break if revised

          errors = (topic.errors.full_messages + post.errors.full_messages).uniq
          # Do not retry if the revision also failed any unrelated validation.
          details = topic.errors.details
          duplicate_title =
            post.errors.empty? && details.present? &&
              details.all? do |attribute, failures|
                attribute == :base &&
                  failures.all? { |failure| failure[:error] == :topic_title_already_used }
              end

          unless duplicate_title && attempt < max_title_attempts - 1
            raise ActiveRecord::RecordNotSaved.new(errors.to_sentence)
          end
        end
      end

      def create_successor(
        rewriter:,
        next_occurrence:,
        original_title:,
        original_raw:,
        recurrence_anchor:,
        successor_hostnames:,
        rendering_user_id:
      )
        return if next_occurrence.nil?

        successor_attributes = {
          "start" => format_date(next_occurrence[:starts_at]),
          "end" => formatted_end(next_occurrence[:ends_at], starts_at: next_occurrence[:starts_at]),
          "hosts" => successor_hostnames.presence&.join(","),
        }

        if event.recurring_topic_mode_reset_on_successor
          successor_attributes.merge!(
            "recurring-topic-mode" => nil,
            "recurringTopicMode" => nil,
            "recurring-topic-mode-reset-on-successor" => nil,
            "recurringTopicModeResetOnSuccessor" => nil,
            "recurring-topic-mode-notify-on-site-default-change" => nil,
            "recurringTopicModeNotifyOnSiteDefaultChange" => nil,
          )
        end

        successor_raw = rewriter.rewrite(successor_attributes)

        # Replace only the previous rollover's generated introduction.
        # Leave any user-authored content untouched.
        previous_prefix = topic.custom_fields[CONTINUATION_PREFIX_TOPIC_CUSTOM_FIELD]
        previous_generated_length_overhead =
          topic.custom_fields[GENERATED_LENGTH_OVERHEAD_TOPIC_CUSTOM_FIELD].to_i
        source_raw = original_raw
        removed_source_prefix_length = 0

        if previous_prefix.present?
          if successor_raw.start_with?(previous_prefix)
            successor_raw = successor_raw.delete_prefix(previous_prefix)
          end

          if source_raw.start_with?(previous_prefix)
            source_raw = source_raw.delete_prefix(previous_prefix)
            removed_source_prefix_length = previous_prefix.length
          end
        end

        previous_generated_length_overhead = [
          previous_generated_length_overhead - removed_source_prefix_length,
          0,
        ].max

        previous_link = "[#{topic.markdown_link_title}](#{post.full_url})"
        continuation_prefix =
          "#{I18n.t("js.post.continue_discussion", postLink: previous_link)}\n\n"

        successor_raw = "#{continuation_prefix}#{successor_raw}"
        generated_length_overhead = [
          successor_raw.length - source_raw.length + previous_generated_length_overhead,
          0,
        ].max

        context[:successor_post] = create_successor_post(
          successor_raw,
          original_title,
          recurrence_anchor:,
          continuation_prefix:,
          rendering_user_id:,
          generated_length_overhead:,
        )

        successor_event = context[:successor_post].event
        if successor_event.recurring_topic_mode.present?
          successor_event.update_column(
            :recurring_topic_mode_overridden_by_id,
            event.recurring_topic_mode_overridden_by_id,
          )
        end

        context[:successor_topic] = context[:successor_post].topic
      end

      def copy_successor_invitees(invitees:, successor_post:)
        return if successor_post.nil?

        copy_recurring_invitees(invitees, successor_post)
      end

      def event_date
        context[:event_date]
      end

      def event
        context[:event]
      end

      def post
        event.post
      end

      def topic
        post.topic
      end

      def create_successor_post(
        raw,
        title,
        recurrence_anchor:,
        continuation_prefix:,
        rendering_user_id:,
        generated_length_overhead:
      )
        PostCreator.create!(
          post.user,
          acting_user: Discourse.system_user,
          guardian: Discourse.system_user.guardian,
          rendering_user_id:,
          system_generated_post_length_overhead: generated_length_overhead,
          title:,
          raw:,
          category: topic.category_id,
          tags: topic.tags.pluck(:name),
          topic_opts: {
            custom_fields: {
              Event::RECURRENCE_ANCHOR_TOPIC_CUSTOM_FIELD => recurrence_anchor.iso8601,
              Event::RECURRENCE_ANCHOR_INITIALIZING_TOPIC_CUSTOM_FIELD => true,
              CONTINUATION_PREFIX_TOPIC_CUSTOM_FIELD => continuation_prefix,
              RENDERING_USER_ID_TOPIC_CUSTOM_FIELD => rendering_user_id,
              GENERATED_LENGTH_OVERHEAD_TOPIC_CUSTOM_FIELD => generated_length_overhead,
            },
          },
        ).reload
      end

      # An existing Event may retain a host who has subsequently become
      # ineligible. A successor is a new Event, so it must only inherit hosts
      # meeting the current new-host validation requirements.
      def eligible_successor_hostnames
        category = topic.category
        event.hosts.filter_map do |host|
          next if !host.active? || host.suspended? || host.staged?
          next if category && !host.guardian.can_see_category?(category)

          host.username
        end
      end

      def snapshot_invitees
        Invitee
          .unscoped
          .where(post_id: event.id)
          .pluck(:user_id, :status, :recurring, :notified)
          .map do |user_id, status, recurring, notified|
            { user_id:, status:, recurring:, notified: }
          end
      end

      def copy_recurring_invitees(invitees, successor_post)
        successor_event = successor_post.event
        successor_topic = successor_post.topic
        going = Invitee.statuses[:going]
        recurring_invitees =
          invitees.select { |invitee| invitee[:status] == going && invitee[:recurring] }

        users_by_id =
          User.where(id: recurring_invitees.map { |invitee| invitee[:user_id] }).index_by(&:id)

        recurring_invitees.each do |invitee|
          user = users_by_id[invitee[:user_id]]
          next if user.nil? || !user.guardian.can_see?(successor_topic)

          successor_invitee =
            Invitee.create!(
              post_id: successor_event.id,
              user_id: invitee[:user_id],
              status: going,
              recurring: true,
              notified: invitee[:notified],
            )

          successor_invitee.update_topic_tracking!
        end
      end

      def archived_title_suffix(event_date)
        date =
          if event.all_day
            format_date(event_date.starts_at)
          else
            event_date.starts_at.in_time_zone(event.rrule_timezone).strftime("%Y-%m-%d")
          end

        " (archived event on #{date})"
      end

      def formatted_end(value, starts_at:)
        return nil if event.original_ends_at.nil?
        return nil if value.nil?

        if event.all_day
          day_span = event.original_ends_at.utc.to_date - event.original_starts_at.utc.to_date
          return (all_day_date(starts_at) + day_span).iso8601
        end

        format_date(value)
      end

      # All-day BBCode dates are UTC calendar dates, whereas recurrence
      # instants follow the anchor's local wall-clock time. Preserve the
      # anchor's calendar-day offset when daylight saving time changes.
      def all_day_date(value)
        anchor = event.recurrence_anchor_starts_at
        timezone = event.rrule_timezone
        day_offset = anchor.utc.to_date - anchor.in_time_zone(timezone).to_date

        value.in_time_zone(timezone).to_date + day_offset
      end

      def format_date(value)
        return all_day_date(value).iso8601 if event.all_day

        local_time = value.in_time_zone(event.rrule_timezone)
        formatted = local_time.strftime("%Y-%m-%d %H:%M:%S")

        if local_time.usec.positive?
          formatted = "#{formatted}.#{local_time.strftime("%6N")}".sub(/0+\z/, "")
        end

        # Preserve the actual instant when local times repeat at DST fall-back.
        "#{formatted} #{local_time.strftime("%:z")}"
      end
    end
  end
end
