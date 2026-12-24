# frozen_string_literal: true

module DiscourseEvents
  module Events
    class Event < ActiveRecord::Base
      PUBLIC_GROUP = "trust_level_0"
      # Keep in sync with the constants of the same name in the
      # DiscoursePostEventEvent JS model.
      EARLY_ACCESS_MINUTES = 30
      GRACE_PERIOD_MINUTES = 10
      MIN_NAME_LENGTH = 5
      MAX_NAME_LENGTH = 255
      MAX_DESCRIPTION_LENGTH = 1000
      MAX_HOSTS = 10
      MAX_LOCATION_LENGTH = 1000
      MAX_URL_LENGTH = 1000
      MAX_RAW_INVITEES = 10
      DEFAULT_DURATION_SECONDS = 3600
      # An event with no end has nothing to pause notifications until, and leaving
      # the webinar is what normally ends the pause, so this only bounds a tab
      # left open.
      OPEN_ENDED_NOTIFICATION_PAUSE = 3.hours
      DEFAULT_TIMEZONE = "UTC"
      RECURRENCE_ANCHOR_TOPIC_CUSTOM_FIELD = "discourse_post_event_recurrence_anchor_starts_at"
      RECURRENCE_ANCHOR_INITIALIZING_TOPIC_CUSTOM_FIELD =
        "discourse_post_event_recurrence_anchor_initializing"
      NOTIFICATION_REMINDER = "notification"
      BUMP_TOPIC_REMINDER = "bumpTopic"
      REMINDER_TYPES = [NOTIFICATION_REMINDER, BUMP_TOPIC_REMINDER]
      MAX_REMINDERS_PER_TYPE = { NOTIFICATION_REMINDER => 2, BUMP_TOPIC_REMINDER => 2 }.freeze
      MAX_REMINDERS = MAX_REMINDERS_PER_TYPE.values.sum

      self.table_name = "discourse_post_event_events"
      self.ignored_columns = %w[starts_at ends_at]

      has_many :registrations,
               class_name: "DiscourseEvents::Events::Registration",
               dependent: :delete_all
      has_many :event_dates, dependent: :destroy
      # this is a cross plugin dependency, only called if chat is enabled
      belongs_to :chat_channel, class_name: "Chat::Channel"
      has_many :invitees, foreign_key: :post_id, dependent: :delete_all
      has_many :event_hosts, -> { order(:position) }, foreign_key: :post_id, dependent: :delete_all
      has_many :hosts, through: :event_hosts, source: :user
      belongs_to :post, foreign_key: :id
      belongs_to :image_upload, class_name: "Upload", optional: true
      has_many :upload_references, as: :target, dependent: :destroy

      scope :visible, -> { where(deleted_at: nil) }
      scope :with_library_form,
            -> { where.not(registration_form_id: nil).where.not(registration_form: nil) }
      scope :with_account_only_registration,
            -> do
              where(
                "discourse_post_event_events.registration_form->>'builtin' = ?",
                RegistrationForm::ACCOUNT_ONLY,
              )
            end
      scope :open, -> { where(closed: false) }
      scope :with_embedded_link,
            -> { where(livestream: true).or(where.not(recording_url: [nil, ""])) }

      before_validation :reset_invalid_livestream
      before_save :chat_channel_sync
      # prepend so it runs before `dependent: :delete_all` wipes the invitees
      before_destroy :reset_invitees_topic_tracking, prepend: true
      before_destroy :detach_registration_reports, if: :registration_topic_id?
      after_save :sync_hosts
      after_save :sync_recurrence_anchor_after_edit
      after_commit :create_livestream_chat_channel, on: %i[create update]
      after_commit :enqueue_warm_livestream_onebox, on: %i[create update]
      after_commit :enqueue_warm_recording_onebox, on: %i[create update]
      after_commit :destroy_topic_custom_field, on: %i[destroy]
      after_commit :create_or_update_event_date, on: %i[create update]
      after_commit :reopen_livestream_chat_channel, on: :update
      after_save do
        if saved_change_to_image_upload_id?
          UploadReference.ensure_exist!(upload_ids: [image_upload_id], target: self)
        end
      end

      validate :raw_invitees_are_groups
      validates :original_starts_at, presence: true
      validates :name,
                length: {
                  in: MIN_NAME_LENGTH..MAX_NAME_LENGTH,
                },
                unless: ->(event) { event.name.blank? }
      validates :description, length: { maximum: MAX_DESCRIPTION_LENGTH }
      validates :location, length: { maximum: MAX_LOCATION_LENGTH }
      validates :url, length: { maximum: MAX_URL_LENGTH }
      validates :recording_url, length: { maximum: MAX_URL_LENGTH }
      validates :max_attendees,
                numericality: {
                  only_integer: true,
                  greater_than: 0,
                  allow_nil: true,
                }

      validate :raw_invitees_length
      validate :ends_before_start
      validate :selected_registration_form_exists,
               if: -> { registration_form_id && will_save_change_to_registration_form_id? }
      validate :allowed_custom_fields
      validate :url_is_a_uri, if: :url_changed?
      validate :hosts_are_valid
      validate :valid_registration_form, if: :registration_form_changed?

      def registration_revision
        return unless registration_form
        Digest::SHA256.hexdigest(
          [registration_form, starts_at, recurrence, recurrence_until, timezone].to_json,
        )
      end

      def registration_host_ids
        (event_hosts.map(&:user_id) + [post.user_id]).uniq
      end

      def requires_registration?
        # RSVP notifications use the account-only form even when the host selects no form.
        registration_form.present? && registration_form["builtin"] != RegistrationForm::ACCOUNT_ONLY
      end

      def registered_for_current_occurrence?(user)
        submissions = registrations.active.where(user_id: user.id, definition: registration_form)
        if recurring?
          submissions =
            submissions.where(
              "occurrence_starts_at = :start OR (recurring AND occurrence_starts_at < :start)",
              start: starts_at,
            )
        end
        invitees.with_status(:going).exists?(user_id: submissions.select(:user_id))
      end

      def has_registration_data?
        registration_form.present? || registration_topic_id.present? || registrations.exists?
      end

      def registration_recipient_ids
        return [] unless post
        User
          .where(id: registration_host_ids)
          .select { |host| host.guardian.can_see?(post) }
          .map(&:id)
      end

      def self.sync_registration_topic_recipients
        # A worker may be creating the first report PM while access changes.
        where
          .not(registration_topic_id: nil)
          .or(where(id: Registration.unreported.select(:event_id)))
          .find_each { |event| event.with_lock { event.sync_registration_topic_recipients } }
      end

      def self.sync_registration_topics_for_hosts(user_ids)
        where(id: EventHost.where(user_id: user_ids).select(:post_id)).or(
          where(id: Post.where(user_id: user_ids).select(:id)),
        ).sync_registration_topic_recipients
      end

      def sync_registration_topic_recipients(recipient_ids = nil)
        return unless registration_topic_id
        topic_ids = registration_report_links.pluck(:topic_id)
        ids = (recipient_ids || registration_recipient_ids) | [Discourse.system_user.id]
        TopicAllowedGroup.where(topic_id: topic_ids).delete_all
        TopicAllowedUser.where(topic_id: topic_ids).where.not(user_id: ids).delete_all
        # Only host synchronization writes memberships for these PMs.
        added =
          TopicAllowedUser.insert_all(
            topic_ids.product(ids).map { |topic_id, user_id| { topic_id:, user_id: } },
            unique_by: %i[topic_id user_id],
            returning: %w[topic_id user_id],
          )
        # Leave existing notification preferences intact when a host rejoins.
        TopicUser.insert_all(
          added.rows.map do |topic_id, user_id|
            {
              topic_id:,
              user_id:,
              notification_level: TopicUser.notification_levels[:watching],
              notifications_reason_id: TopicUser.notification_reasons[:plugin_changed],
              notifications_changed_at: Time.current,
            }
          end,
          unique_by: %i[topic_id user_id],
        )
        Topic.private_messages.find_by(id: registration_topic_id)
      end

      def self.attributes_protected_by_default
        super - %w[id]
      end

      # Hosts are set as a list of user ids so that `update_with_params!` can
      # carry them alongside the column attributes. `sync_hosts` applies them.
      def host_user_ids
        defined?(@host_user_ids) ? @host_user_ids : event_hosts.map(&:user_id)
      end

      def host_user_ids=(ids)
        @host_user_ids = Array(ids).map(&:to_i).uniq
      end

      def reset_invalid_livestream
        self.livestream = false if livestream? && !(allowed_livestream_url? && post&.is_first_post?)
        self.allow_anonymous_livestream = false unless livestream?
      end

      def allowed_livestream_url?
        DiscourseEvents::Livestream::AllowedHosts.allows_url?(livestream_url)
      end

      def create_livestream_chat_channel
        return unless livestream? && SiteSetting.chat_enabled
        return unless post&.is_first_post?
        return if post.topic.blank?

        DiscourseEvents::Livestream.handle_topic_chat_channel_creation(post.topic)
      end

      # The chat closes once the event ends, so an event moved back into the
      # future, or made recurring, needs it open again.
      def reopen_livestream_chat_channel
        return unless livestream? && SiteSetting.chat_enabled
        return if !occurrences_remaining?

        topic_chat_channel =
          DiscourseEvents::Livestream::TopicChatChannel.includes(:chat_channel).find_by(
            topic_id: post&.topic_id,
            closed_on_event_end: true,
          )
        return if !topic_chat_channel&.chat_channel&.closed?

        topic_chat_channel.chat_channel.open!(Discourse.system_user)
      end

      def livestream_onebox_eligible?
        return false if !livestream? || protected_zoom_link?
        return false if requires_registration? && zoom_link?

        allowed_livestream_url? && !is_zoom_livestream?
      end

      # A stored onebox is only good for the link and the settings it was
      # generated under.
      def stored_onebox(column, link)
        return if self[:"#{column}_url"] != link
        return if self[:"#{column}_policy"] != StoredOneboxPolicy.digest

        self[column]
      end

      def enqueue_warm_livestream_onebox
        if !saved_change_to_livestream? && !saved_change_to_location? && !saved_change_to_url?
          return
        end
        warm_livestream_onebox
      end

      def warm_livestream_onebox
        return if !livestream_onebox_eligible?

        Jobs.enqueue(:warm_livestream_onebox, event_id: id, url: livestream_url)
      end

      # The raw allows a recording without a scheme; oneboxing needs one.
      def recording_link
        return if recording_url.blank?
        recording_url.match?(%r{\Ahttps?://}i) ? recording_url : "https://#{recording_url}"
      end

      def enqueue_warm_recording_onebox
        warm_recording_onebox if saved_change_to_recording_url?
      end

      def warm_recording_onebox
        return if recording_link.blank?

        Jobs.enqueue(:warm_recording_onebox, event_id: id, url: recording_link)
      end

      def destroy_topic_custom_field
        return if !post&.is_first_post?

        TopicCustomField.where(
          topic_id: post.topic_id,
          name: [
            TOPIC_POST_EVENT_STARTS_AT,
            TOPIC_POST_EVENT_ENDS_AT,
            TOPIC_POST_EVENT_ALL_DAY,
            RECURRENCE_ANCHOR_TOPIC_CUSTOM_FIELD,
          ],
        ).delete_all
      end

      def create_or_update_event_date
        return unless dates_changed? || completed_recurrence_reactivated?
        return set_next_recurrent_event_date if advancing_recurrence?
        return unless sync_event_date

        reset_non_going_invitees
        notify_if_new_event
        publish_update!
      end

      def set_next_recurrent_event_date
        return unless sync_event_date

        reset_invitees_for_next_occurrence
        DB.after_commit do
          notify_if_new_event
          publish_update!
        end
      end

      def set_topic_bump
        return if closed

        bump = parsed_reminders.find { |reminder| reminder[:type] == BUMP_TOPIC_REMINDER }
        return if bump.nil?

        date = starts_at - Event.reminder_offset(bump)
        Jobs.enqueue(:discourse_post_event_bump_topic, topic_id: post.topic_id, date: date.iso8601)
      end

      def parsed_reminders
        counts_by_type = Hash.new(0)

        reminders
          .to_s
          .split(",")
          .filter_map do |reminder|
            unit, value, type = Event.split_reminder(reminder)
            next if !Event.valid_reminder_unit?(unit)

            { type: type.presence || NOTIFICATION_REMINDER, value: value.to_i, unit: unit }
          end
          .index_by { |reminder| [reminder[:type], Event.reminder_offset(reminder).to_i] }
          .values
          .select do |reminder|
            type = reminder[:type]
            (counts_by_type[type] += 1) <= MAX_REMINDERS_PER_TYPE.fetch(type, 0)
          end
      end

      def self.reminder_type(reminder)
        split_reminder(reminder)&.last.presence || NOTIFICATION_REMINDER
      end

      def self.split_reminder(reminder)
        parts = reminder.strip.split(".")
        return if !parts.size.between?(2, 3)

        unit, value, type = parts.reverse
        unit = "#{unit}s" if %w[minute hour day week].include?(unit)
        [unit, value, type]
      end

      def self.reminder_offset(reminder)
        reminder[:value].public_send(reminder[:unit])
      end

      def self.valid_reminder_unit?(unit)
        ActiveSupport::Duration::PARTS.any? { |part| part.to_s == unit }
      end

      def self.valid_reminder?(reminder)
        unit, value, type = split_reminder(reminder)

        valid_reminder_unit?(unit) && value.match?(/\A[+-]?\d+\z/) &&
          (type.nil? || REMINDER_TYPES.include?(type))
      end

      def expired?
        return recurrence_expired? if recurring?

        (ends_at || starts_at.end_of_day) <= Time.now
      end

      # Mirrors `currentlyWithinEventTimeframe` in the DiscoursePostEventEvent JS
      # model: joining opens EARLY_ACCESS_MINUTES before the start and, when the
      # event has an end time, closes GRACE_PERIOD_MINUTES after it.
      def currently_within_event_timeframe?
        now = Time.zone.now

        if all_day
          opens_at = starts_at.beginning_of_day
          closes_at = (ends_at || starts_at).end_of_day
          return opens_at <= now && now <= closes_at
        end

        return false if now < starts_at - EARLY_ACCESS_MINUTES.minutes
        ends_at.nil? || now < ends_at + GRACE_PERIOD_MINUTES.minutes
      end

      def starts_at
        current_event_date&.starts_at || original_starts_at
      end

      def notification_pause_ends_at
        return (ends_at || starts_at).end_of_day if all_day

        ends_at || OPEN_ENDED_NOTIFICATION_PAUSE.from_now
      end

      # Between occurrences of a recurring livestream there is nothing to chat
      # alongside, so the chat only docks around each one.
      def livestream_chat_active?
        return false if !livestream? || expired?
        !recurring? || currently_within_event_timeframe?
      end

      def ends_at
        current_event_date&.ends_at || original_ends_at
      end

      def current_event_date
        if association(:event_dates).loaded?
          pending = event_dates.select { |d| d.finished_at.nil? }
          pending.max_by(&:starts_at) || event_dates.max_by { |d| [d.updated_at, d.id] }
        else
          event_dates.current_first.first
        end
      end

      def on_going_event_invitees
        if !ends_at && starts_at < Time.now && (!all_day || starts_at.end_of_day <= Time.now)
          return []
        end

        if ends_at
          extended_ends_at =
            ends_at + SiteSetting.discourse_post_event_edit_notifications_time_extension.minutes
          return [] if !(starts_at..extended_ends_at).cover?(Time.now)
        end

        invitees.where(status: DiscourseEvents::Events::Invitee.statuses[:going])
      end

      def raw_invitees_length
        if raw_invitees && raw_invitees.length > MAX_RAW_INVITEES
          errors.add(
            :base,
            I18n.t(
              "discourse_post_event.errors.models.event.raw_invitees_length",
              count: MAX_RAW_INVITEES,
            ),
          )
        end
      end

      def raw_invitees_are_groups
        return if raw_invitees.blank?

        non_group_invitees = raw_invitees - Group.where(name: raw_invitees).pluck(:name)
        return if non_group_invitees.blank?

        if User.where(username: non_group_invitees).exists?
          errors.add(
            :base,
            I18n.t("discourse_post_event.errors.models.event.raw_invitees.only_group"),
          )
        end
      end

      def valid_registration_form
        return if registration_form.nil?
        error =
          RegistrationForm.definition_error(
            registration_form,
            allow_account_only: registration_form_id.nil?,
          )
        if error
          errors.add(
            :registration_form,
            I18n.t("discourse_post_event.errors.models.event.#{error}"),
          )
        end
      end

      def hosts_are_valid
        ids = host_user_ids
        return if ids.blank?

        if ids.length > MAX_HOSTS
          errors.add(
            :base,
            I18n.t("discourse_post_event.errors.models.event.too_many_hosts", count: MAX_HOSTS),
          )
          return
        end

        known_ids = User.human_users.not_staged.where(id: ids).pluck(:id)
        return if (ids - known_ids).empty?

        errors.add(:base, I18n.t("discourse_post_event.errors.models.event.invalid_hosts"))
      end

      def ends_before_start
        if original_starts_at && original_ends_at && original_starts_at >= original_ends_at
          errors.add(
            :base,
            I18n.t("discourse_post_event.errors.models.event.ends_at_before_starts_at"),
          )
        end
      end

      def selected_registration_form_exists
        # Hold the form until this event is saved so removal sees any new use.
        unless RegistrationForm.lock("FOR SHARE").exists?(registration_form_id)
          errors.add(
            :base,
            I18n.t("discourse_post_event.errors.models.event.unknown_registration_form"),
          )
        end
      end

      def url_is_a_uri
        return if Parser.valid_url?(url)

        errors.add(:base, I18n.t("discourse_post_event.errors.models.event.invalid_url"))
      end

      def allowed_custom_fields
        allowed_custom_fields = SiteSetting.discourse_post_event_allowed_custom_fields.split("|")
        custom_fields.each do |key, value|
          if !allowed_custom_fields.include?(key)
            errors.add(
              :base,
              I18n.t(
                "discourse_post_event.errors.models.event.custom_field_is_invalid",
                field: key,
              ),
            )
          end
        end
      end

      def create_invitees(attrs)
        timestamp = Time.now
        attrs.map! do |attr|
          { post_id: id, created_at: timestamp, updated_at: timestamp }.merge(attr)
        end
        result = invitees.insert_all!(attrs)

        # batch event does not call callback
        ChatChannelSync.sync(self) if chat_enabled?

        result
      end

      def notify_invitees!(predefined_attendance: false)
        invitees
          .where(notified: false)
          .find_each do |invitee|
            create_notification!(
              invitee.user,
              post,
              predefined_attendance: predefined_attendance && !invitee.status.nil?,
            )
            invitee.update!(notified: true)
          end
      end

      def notify_missing_invitees!
        missing_users.each { |user| create_notification!(user, post) } if private?
      end

      def create_notification!(user, post, predefined_attendance: false)
        return if post.event.starts_at < Time.current
        return if !Guardian.new(user).can_see?(post)

        message =
          if predefined_attendance
            "discourse_post_event.notifications.invite_user_predefined_attendance_notification"
          else
            "discourse_post_event.notifications.invite_user_notification"
          end

        attrs = {
          notification_type: Notification.types[:event_invitation] || Notification.types[:custom],
          topic_id: post.topic_id,
          post_number: post.post_number,
          data: {
            user_id: user.id,
            topic_title: name || post.topic.title,
            display_username: post.user.username,
            message: message,
            event_name: name,
          }.to_json,
        }

        user.notifications.consolidate_or_create!(attrs)
      end

      def ongoing?
        return false if closed || expired?
        finishes_at = ends_at || starts_at.end_of_day
        (starts_at..finishes_at).cover?(Time.now)
      end

      def going_count
        invitees.where(status: Invitee.statuses[:going]).count
      end

      def at_capacity?
        going_count >=
          [max_attendees, SiteSetting.discourse_post_event_max_attendees_limit].compact.min
      end

      def self.statuses
        @statuses ||= Enum.new(standalone: 0, public: 1, private: 2)
      end

      def self.resolve_status(raw_status, fallback)
        statuses[raw_status&.to_sym] || fallback
      end

      def public?
        status == Event.statuses[:public]
      end

      def standalone?
        status == Event.statuses[:standalone]
      end

      def private?
        status == Event.statuses[:private]
      end

      def recurring?
        recurrence.present?
      end

      # Unlike `expired?`, also false for a series whose cutoff falls after its
      # last occurrence.
      def occurrences_remaining?(after: Time.current)
        return false if expired?
        return true if !recurring?
        calculate_next_occurrence_from(after).present?
      end

      def most_likely_going(limit = SiteSetting.displayed_invitees_limit)
        going = invitees.order(%i[status created_at user_id]).limit(limit).to_a

        if private? && going.size < limit
          # invitees are only created when an attendance is set
          # so we create a dummy invitee object with only what's needed for serializer
          going +=
            missing_users(going.map(&:user_id))
              .limit(limit - going.size)
              .map { |user| Invitee.new(user: user, post_id: id) }
        end

        going
      end

      def publish_update!
        post.publish_message!("/discourse-post-event/#{post.topic_id}", id: id)
      end

      def fetch_users
        @fetched_users ||= Invitee.extract_uniq_usernames(raw_invitees)
      end

      def enforce_private_invitees!
        pruned = invitees.where.not(user_id: fetch_users.select(:id))
        pruned_user_ids = pruned.pluck(:user_id)
        pruned.delete_all
        Registration.withdraw!(event: self, user_id: pruned_user_ids)
        Invitee.reset_topic_tracking!(user_ids: pruned_user_ids, topic_id: post.topic_id)
        unfollow_livestream_chat(pruned_user_ids)
      end

      # Unfollow users from the livestream chat channel once they are no longer
      # attending (e.g. pruned when a private event's invited groups change). Chat
      # following tracks attendance, so removed attendees should not keep the
      # channel in their chat list.
      def unfollow_livestream_chat(user_ids)
        return if user_ids.blank?

        channel = post.topic.topic_chat_channel&.chat_channel
        return if channel.nil?

        manager = Chat::ChannelMembershipManager.new(channel)
        User
          .where(id: user_ids)
          .find_each do |user|
            membership = manager.unfollow(user)
            next if membership.nil?
            DiscourseEvents::Livestream.publish_livestream_chat_status(membership, user:)
          end
      end

      def user_in_invited_group?(user, group_names: nil)
        return false if user.blank? || raw_invitees.blank?

        return (Array(raw_invitees) & Array(group_names)).any? unless group_names.nil?

        GroupUser.where(
          user_id: user.id,
          group_id: Group.where(name: raw_invitees).select(:id),
        ).exists?
      end

      # Unlike can_user_update_attendance?, this stays true after the event
      # closes or expires so attendees keep access to the livestream chat.
      #
      # Callers serializing many events at once (e.g. the chat channel list) can
      # pass preloaded group_names to avoid a per-event query.
      def can_access_livestream_chat?(user, group_names: nil)
        return true if !private?
        return false if user.blank?
        return true if user.staff?

        user_in_invited_group?(user, group_names:)
      end

      def can_user_update_attendance?(user, group_names: nil)
        return false if user.blank? || closed || expired?
        return true if public?

        private? && user_in_invited_group?(user, group_names:)
      end

      def sync_image_to_post_and_topic(generate_thumbnails: false)
        return unless image_upload_id

        post.update_column(:image_upload_id, image_upload_id)
        if post.is_first_post?
          post.topic.update_column(:image_upload_id, image_upload_id)
          if generate_thumbnails
            extra_sizes =
              ThemeModifierHelper.new(
                theme_ids: Theme.user_selectable.pluck(:id),
              ).topic_thumbnail_sizes
            post.topic.generate_thumbnails!(extra_sizes: extra_sizes)
          end
        end
      end

      def self.handle_post_event_webhooks(post, event_before)
        if post.event
          hook = event_before ? :calendar_event_updated : :calendar_event_created
          WebHook.enqueue_calendar_event_hooks(hook, post.event)
        elsif event_before
          payload = WebHook.build_calendar_event_payload(event_before)
          WebHook.enqueue_calendar_event_hooks(:calendar_event_destroyed, event_before, payload)
        end
      end

      def missing_users(excluded_ids = invitees.select(:user_id))
        users = User.real.activated.not_silenced.not_suspended.not_staged

        if raw_invitees.present?
          # Public events store a fixed key even when the group has a localized name.
          groups =
            if public? && raw_invitees == [PUBLIC_GROUP]
              Group.where(id: Group::AUTO_GROUPS[:trust_level_0])
            else
              Group.where(name: raw_invitees)
            end
          user_ids = users.joins(:groups).merge(groups).where.not(id: excluded_ids).select(:id)
          User.where(id: user_ids)
        elsif private?
          User.none
        else
          users.where.not(id: excluded_ids)
        end
      end

      SUGGESTED_USERS_LIMIT = 10

      # Users that could be invited to this event, ranked by how closely their
      # username matches +filter+ (exact match first). Already-invited users are
      # excluded, optionally narrowed to a given attendance +type+.
      def suggested_users(filter, type: nil)
        excluded = type ? invitees.with_status(type) : invitees

        missing_users(excluded.select(:user_id))
          .where(
            "LOWER(username) LIKE :filter",
            filter: "%#{User.sanitize_sql_like(filter.downcase)}%",
          )
          .order(
            DB.sql_fragment(
              "CASE WHEN LOWER(username) = ? THEN 0 ELSE 1 END ASC, LOWER(username) ASC",
              filter.downcase,
            ),
          )
          .limit(SUGGESTED_USERS_LIMIT)
      end

      def update_with_params!(params)
        apply_params_for_status(params) { update!(it) }
      end

      def update_with_params(params)
        apply_params_for_status(params) { update(it) }
      end

      def chat_channel_sync
        if chat_enabled && chat_channel_id.blank? && post.last_editor_id.present?
          DiscourseEvents::Events::ChatChannelSync.sync(
            self,
            guardian: Guardian.new(User.find_by(id: post.last_editor_id)),
          )
        end
      end

      def recurrence_anchor_starts_at
        anchor = post&.topic&.custom_fields&.[](RECURRENCE_ANCHOR_TOPIC_CUSTOM_FIELD)
        anchor.present? ? Time.iso8601(anchor) : original_starts_at
      end

      def calculate_next_date
        if recurrence.blank? || original_starts_at > Time.current
          return original_starts_at, original_ends_at
        end

        next_starts_at = calculate_next_recurring_date
        return nil unless next_starts_at

        [next_starts_at, derive_next_ends_at(next_starts_at)]
      end

      def calculate_next_occurrence_from(from_time)
        return nil if recurrence.blank?
        if original_starts_at > from_time
          return { starts_at: original_starts_at, ends_at: original_ends_at }
        end

        next_starts_at = calculate_next_recurring_date_from(from_time)
        return nil unless next_starts_at

        { starts_at: next_starts_at, ends_at: derive_next_ends_at(next_starts_at) }
      end

      def recurring_occurrences(after:, limit:, before: nil)
        return [] if limit <= 0

        each_recurring_occurrence(after:, before:).first(limit)
      end

      def each_recurring_occurrence(after:, before: nil)
        return enum_for(__method__, after:, before:) unless block_given?
        return if recurrence.blank?

        if original_starts_at >= after
          return if before && original_starts_at >= before
          yield({ starts_at: original_starts_at, ends_at: original_ends_at })
          after = original_starts_at + 1.second
        end

        after_in_tz = after.in_time_zone(timezone)
        before_in_tz = before&.in_time_zone(timezone)
        rule = recurrence_rule
        interval_days = { "every_two_weeks" => 14, "every_four_weeks" => 28 }[recurrence]
        if interval_days
          original = original_starts_at.in_time_zone(timezone)
          cycles = [(after_in_tz.to_date - original.to_date).to_i / interval_days, 0].max
          rebased = original + (cycles * interval_days).days
          while rebased.to_date != original.to_date + cycles * interval_days ||
                  rebased.strftime("%H:%M:%S") != original.strftime("%H:%M:%S")
            cycles -= 1
            rebased = original + (cycles * interval_days).days
          end
          # Skip old cycles without letting a DST gap change the recurrence's wall time.
          rule =
            RRule::Rule.new(
              RRuleConfigurator.rule(
                recurrence:,
                starts_at: original,
                recurrence_until: recurrence_until&.in_time_zone(timezone),
              ),
              dtstart: rebased,
              tzid: rrule_timezone,
            )
        end
        rule.each(floor_date: after_in_tz) do |starts_at|
          next if starts_at < after_in_tz
          break if before_in_tz && starts_at >= before_in_tz
          yield({ starts_at:, ends_at: derive_next_ends_at(starts_at) })
        end
      end

      def duration
        return nil unless original_starts_at

        duration_seconds =
          original_ends_at ? original_ends_at - original_starts_at : DEFAULT_DURATION_SECONDS
        hours = (duration_seconds / 3600)
        minutes = ((duration_seconds % 3600) / 60)
        seconds = (duration_seconds % 60)

        sprintf("%02d:%02d:%02d", hours, minutes, seconds)
      end

      def rrule_timezone
        timezone || DEFAULT_TIMEZONE
      end

      def public_livestream_url
        location || url
      end

      def protected_zoom_link?
        source = public_livestream_url
        source&.end_with?("/zoom") && post &&
          source == DiscourseEvents::Livestream::ProtectedZoomLink.public_url(post.topic_id)
      end

      def livestream_url
        return public_livestream_url unless protected_zoom_link?
        post.event_zoom_link&.value
      end

      def zoom_link?
        protected_zoom_link? ||
          DiscourseEvents::Livestream::ZoomUrlParser.zoom_url?(public_livestream_url)
      end

      def is_zoom_livestream?
        SiteSetting.livestream_zoom_enabled && livestream? && zoom_link?
      end

      private

      def registration_report_links
        # The value/name index only covers values shorter than 400 characters.
        TopicCustomField.where(name: Registration::REPORT_EVENT_FIELD, value: id.to_s).where(
          "char_length(value) < 400",
        )
      end

      def detach_registration_reports
        sync_registration_topic_recipients([])
        registration_report_links.update_all(value: "deleted")
      end

      # A successor's displayed start can differ from the original series
      # anchor. Explicit edits may change the recurrence pattern.
      def sync_recurrence_anchor_after_edit
        return if recurrence.blank?

        changed_start = saved_change_to_original_starts_at?
        changed_rule =
          saved_change_to_recurrence? || saved_change_to_timezone? || saved_change_to_all_day?

        return if !changed_start && !changed_rule

        source_topic = post&.topic
        return if source_topic.blank?

        field = RECURRENCE_ANCHOR_TOPIC_CUSTOM_FIELD
        stored_anchor = source_topic.custom_fields[field]
        return if stored_anchor.blank?

        # Only a successor created with a pre-seeded anchor should preserve
        # that anchor during its first Event save. A new Event on an existing
        # Topic must still discard any stale recurrence anchor.
        if previously_new_record? &&
             source_topic.custom_fields.delete(RECURRENCE_ANCHOR_INITIALIZING_TOPIC_CUSTOM_FIELD)
          source_topic.save_custom_fields
          return
        end

        new_start = original_starts_at.in_time_zone(rrule_timezone)

        previous_start = original_starts_at_before_last_save
        changed_date =
          changed_start &&
            (
              previous_start.nil? ||
                previous_start.in_time_zone(rrule_timezone).to_date != new_start.to_date
            )

        new_anchor =
          if changed_rule || changed_date
            original_starts_at
          else
            Time
              .iso8601(stored_anchor)
              .in_time_zone(rrule_timezone)
              .change(hour: new_start.hour, min: new_start.min, sec: new_start.sec)
          end

        source_topic.custom_fields[field] = new_anchor.iso8601
        source_topic.save_custom_fields
      end

      # Diff-replaces the host rows so `position` mirrors the order the ids
      # arrived in, leaving rows that already match untouched.
      def sync_hosts
        return unless defined?(@host_user_ids)

        desired = @host_user_ids
        remove_instance_variable(:@host_user_ids)

        existing = EventHost.where(post_id: id).index_by(&:user_id)
        stale_ids = existing.keys - desired
        EventHost.where(post_id: id, user_id: stale_ids).delete_all if stale_ids.present?

        timestamp = Time.zone.now
        inserts = []
        desired.each_with_index do |user_id, position|
          host = existing[user_id]

          if host.nil?
            inserts << {
              post_id: id,
              user_id:,
              position:,
              created_at: timestamp,
              updated_at: timestamp,
            }
          elsif host.position != position
            host.update_columns(position:, updated_at: timestamp)
          end
        end
        EventHost.insert_all!(inserts) if inserts.present?

        association(:event_hosts).reset
        if stale_ids.any? || inserts.any?
          self.class.where(id: id).sync_registration_topic_recipients
        end
      end

      def apply_params_for_status(params)
        case params[:status] ? params[:status].to_i : status
        when Event.statuses[:private]
          params =
            params.merge(
              raw_invitees: Array(params.fetch(:raw_invitees, raw_invitees)) - [PUBLIC_GROUP],
            )
          return self if !yield(params)
          enforce_private_invitees!
        when Event.statuses[:public]
          return self if !yield(params.merge(raw_invitees: [PUBLIC_GROUP]))
        when Event.statuses[:standalone]
          return self if !yield(params.merge(raw_invitees: []))
          invitees.destroy_all
        end

        publish_update!
        self
      end

      def reset_invitees_topic_tracking
        topic_id = post&.topic_id
        return if topic_id.nil?

        Invitee.reset_topic_tracking!(user_ids: invitees.pluck(:user_id), topic_id:)
      end

      def dates_changed?
        saved_change_to_original_starts_at || saved_change_to_original_ends_at
      end

      def completed_recurrence_reactivated?
        recurring? && saved_change_to_recurrence_until? &&
          recurrence_until_before_last_save.present? &&
          recurrence_until_before_last_save < Time.current && !expired? &&
          !event_dates.pending.exists?
      end

      def advancing_recurrence?
        recurrence.present? && original_starts_at <= Time.current
      end

      def sync_event_date
        return false if closed

        next_date_result = calculate_next_date

        if next_date_result.nil?
          event_dates.update_all(finished_at: Time.current)
          return false
        end

        starts_at, ends_at = next_date_result
        finish_previous_event_dates(starts_at) if dates_changed?
        upsert_event_date(starts_at, ends_at)
        true
      end

      def recurrence_expired?
        recurrence_until.present? && recurrence_until < Time.current
      end

      def derive_next_ends_at(next_starts_at)
        if original_ends_at
          next_starts_at + (original_ends_at - original_starts_at)
        elsif all_day
          next_starts_at.end_of_day
        else
          next_starts_at + DEFAULT_DURATION_SECONDS
        end
      end

      def finish_previous_event_dates(current_starts_at)
        existing_date = event_dates.find_by(starts_at: current_starts_at)
        event_dates
          .where.not(id: existing_date&.id)
          .where(finished_at: nil)
          .update_all(finished_at: Time.current)
      end

      def upsert_event_date(starts_at, ends_at)
        finished_at = ends_at && ends_at < Time.current ? ends_at : nil

        existing_date = event_dates.find_by(starts_at:)

        if existing_date
          # Only update if something actually changed
          unless existing_date.ends_at == ends_at && existing_date.finished_at == finished_at
            existing_date.update!(ends_at:, finished_at:)
          end
        else
          event_dates.create!(starts_at:, ends_at:, finished_at:)
        end
      end

      def reset_non_going_invitees
        invitees
          .where.not(status: Invitee.statuses[:going])
          .update_all(status: nil, notified: false, recurring: false)
      end

      def reset_invitees_for_next_occurrence
        # Keep the columns qualified: PostgreSQL updates a joined relation through an alias, so an
        # unqualified name matches two copies of the table.
        invitees
          .where.not(status: Invitee.statuses[:going])
          .or(invitees.where(recurring: false))
          .update_all(status: nil, notified: false, recurring: false)
      end

      def notify_if_new_event
        return if advancing_recurrence?

        notify_invitees!
        notify_missing_invitees!
      end

      def calculate_next_recurring_date
        timezone_starts_at = recurrence_anchor_starts_at.in_time_zone(timezone)
        timezone_recurrence_until = recurrence_until&.in_time_zone(timezone)

        DiscourseEvents::Events::RRuleGenerator.generate(
          starts_at: timezone_starts_at,
          timezone: rrule_timezone,
          recurrence: recurrence,
          recurrence_until: timezone_recurrence_until,
          dtstart: timezone_starts_at,
        ).first
      end

      def calculate_next_recurring_date_from(from_time)
        from_time_in_tz = from_time.in_time_zone(timezone)

        recurrence_rule
          .between(from_time_in_tz - 1.hour, from_time_in_tz + 1.year)
          .find { |date| date >= from_time_in_tz }
      end

      def recurrence_rule
        timezone_starts_at = recurrence_anchor_starts_at.in_time_zone(timezone)
        timezone_recurrence_until = recurrence_until&.in_time_zone(timezone)

        RRule::Rule.new(
          DiscourseEvents::Events::RRuleConfigurator.rule(
            recurrence_until: timezone_recurrence_until,
            recurrence: recurrence,
            starts_at: timezone_starts_at,
          ),
          dtstart: timezone_starts_at,
          tzid: rrule_timezone,
        )
      end
    end
  end
end

# == Schema Information
#
# Table name: discourse_post_event_events
#
#  id                           :bigint           not null, primary key
#  all_day                      :boolean          default(FALSE), not null
#  allow_anonymous_livestream   :boolean          default(FALSE), not null
#  chat_enabled                 :boolean          default(FALSE), not null
#  closed                       :boolean          default(FALSE), not null
#  custom_fields                :jsonb            not null
#  deleted_at                   :datetime
#  description                  :string(1000)
#  livestream                   :boolean          default(FALSE), not null
#  livestream_onebox            :text
#  livestream_onebox_policy     :text
#  livestream_onebox_url        :text
#  location                     :string(1000)
#  max_attendees                :integer
#  minimal                      :boolean
#  name                         :string
#  original_ends_at             :datetime
#  original_starts_at           :datetime         not null
#  raw_invitees                 :string           is an Array
#  recording_onebox             :text
#  recording_onebox_policy      :text
#  recording_onebox_url         :text
#  recording_url                :string(1000)
#  recurrence                   :string
#  recurrence_until             :datetime
#  registration_form            :jsonb
#  registration_notify          :boolean          default(TRUE), not null
#  registration_summary_pending :boolean          default(FALSE), not null
#  reminders                    :string
#  show_local_time              :boolean          default(FALSE), not null
#  status                       :integer          default(0), not null
#  timezone                     :string
#  url                          :string(1000)
#  chat_channel_id              :bigint
#  image_upload_id              :bigint
#  registration_form_id         :bigint
#  registration_topic_id        :bigint
#
# Indexes
#
#  idx_events_with_pending_registration_summary               (id) WHERE registration_summary_pending
#  index_discourse_post_event_events_on_image_upload_id       (image_upload_id)
#  index_discourse_post_event_events_on_registration_form_id  (registration_form_id) WHERE ((registration_form_id IS NOT NULL) AND (deleted_at IS NULL))
#
