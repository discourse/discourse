# frozen_string_literal: true

class UserSilencer
  attr_reader :user_history

  def initialize(user, by_user = nil, opts = {})
    @user, @by_user, @opts = user, by_user, opts
  end

  def self.silence(user, by_user = nil, opts = {})
    UserSilencer.new(user, by_user, opts).silence
  end

  def self.auto_silence(user, by_user = nil, opts = {})
    UserSilencer.new(user, by_user, opts).auto_silence
  end

  def self.unsilence(user, by_user = nil, opts = {})
    UserSilencer.new(user, by_user, opts).unsilence
  end

  def self.was_silenced_for?(post)
    return false if post.blank?

    UserHistory.where(action: UserHistory.actions[:silence_user], post: post).exists?
  end

  def silence
    return false if @user.staff?
    hide_posts unless @opts[:keep_posts]
    return false if @user.silenced?
    @user.silenced_till = @opts[:silenced_till] || 1000.years.from_now
    if @user.save
      # Despite its name, silenced_by_staff is the default notice for automatic holds.
      message_type = @opts[:message] || :silenced_by_staff

      details = StaffMessageFormat.new(:silence, @opts[:reason], @opts[:message_body]).format

      context = "#{message_type}: #{@opts[:reason]}"

      if @by_user
        log_params = { context: context, details: details, reviewable_id: @opts[:reviewable_id] }
        log_params[:post_id] = @opts[:post_id].to_i if @opts[:post_id]

        @user_history = StaffActionLogger.new(@by_user).log_silence_user(@user, log_params)
      end

      silence_message_params =
        Dsa::AppealInstructions.message_options.merge(notice_options(message_type, details))

      DiscourseEvent.trigger(
        :user_silenced,
        user: @user,
        silenced_by: @by_user,
        reason: @opts[:reason],
        message: @opts[:message_body],
        user_history: @user_history,
        post_id: @opts[:post_id],
        silenced_till: @user.silenced_till,
        silenced_at: DateTime.now,
        silence_message_params: silence_message_params,
      )

      SystemMessage.create(@user, message_type, silence_message_params)
      true
    end
  end

  def auto_silence
    if silence
      notify_moderators
      true
    else
      false
    end
  end

  def hide_posts
    return unless @user.trust_level == TrustLevel[0]

    loop do
      busy_topic_id = nil
      Post.transaction(requires_new: true) do
        newly_hidden_ids =
          DB.query_single(
            <<~SQL,
              UPDATE posts
              SET hidden = true, hidden_reason_id = COALESCE(hidden_reason_id, :reason_id)
              WHERE user_id = :user_id
                AND created_at > :since
                AND deleted_at IS NULL
                AND NOT hidden
              RETURNING id
            SQL
            user_id: @user.id,
            since: 24.hours.ago,
            reason_id: Post.hidden_reasons[:new_user_spam_threshold_reached],
          )

        topic_ids =
          Post
            .where(user_id: @user.id, post_number: 1)
            .where("created_at > ?", 24.hours.ago)
            .pluck(:topic_id)
        # Hide handlers can invalidate both current and former topics of a moved post.
        affected_ids = topic_ids | Post.where(id: newly_hidden_ids).pluck(:topic_id)
        affected_ids |=
          MovedPost
            .where(new_post_id: newly_hidden_ids)
            .where("old_post_id = new_post_id")
            .pluck(:old_topic_id)
        topics = Topic.with_deleted.where(id: affected_ids).order(:id)
        locked_ids = topics.lock("FOR UPDATE SKIP LOCKED").pluck(:id)
        busy_topic_id = topics.where.not(id: locked_ids).pick(:id)
        raise ActiveRecord::Rollback if busy_topic_id

        unless topic_ids.empty?
          Topic.where(id: topic_ids).update_all(visible: false, excerpt: nil)
          TopicLocalization.where(topic_id: topic_ids).update_all(excerpt: nil)
          CategoryFeaturedTopic.where(topic_id: topic_ids).delete_all
        end

        DiscourseEvent.trigger(:before_bulk_post_hidden, affected_ids) if newly_hidden_ids.size > 1
        Post
          .where(id: newly_hidden_ids)
          .find_each { |post| DiscourseEvent.trigger(:post_hidden, post) }
      end
      break unless busy_topic_id

      # A post move may own the topic and need one of our posts. Wait after releasing the posts,
      # then release that topic before retrying in the original lock order.
      Topic.transaction(requires_new: true) do
        Topic.with_deleted.where(id: busy_topic_id).lock.pick(:id)
        raise ActiveRecord::Rollback
      end
    end
  end

  def unsilence
    return false if @user.silenced_till.blank?

    @user.silenced_till = nil
    if @user.save
      DiscourseEvent.trigger(:user_unsilenced, user: @user, by_user: @by_user)
      SystemMessage.create(@user, :unsilenced)
      if @by_user
        StaffActionLogger.new(@by_user).log_unsilence_user(
          @user,
          reviewable_id: @opts[:reviewable_id],
        )
      end
    end
  end

  private

  def notice_options(message_type, reason)
    unless message_type.to_s == "moderator_silence"
      return { post_alert_options: { skip_send_email: true } }
    end

    locale = @user.effective_locale
    options = { locale:, site_name: SiteSetting.title }
    decision =
      if @user.silenced_forever?
        I18n.t("system_messages.moderator_silence.indefinite", **options)
      else
        I18n.t(
          "system_messages.moderator_silence.timed",
          **options,
          silenced_till: formatted_silence_end,
        )
      end

    if @opts[:reason_key]
      reason =
        StaffMessageFormat.format_preset(
          :silence,
          @opts[:reason_key],
          @opts[:message_body],
          locale:,
        )
    end

    options = { decision:, reason:, from_system: true }
    options[:community_rule] = @opts[:community_rule] if @opts[:community_rule]
    options
  end

  def formatted_silence_end
    timezone =
      ActiveSupport::TimeZone[@user.user_option.timezone.presence || "UTC"] ||
        ActiveSupport::TimeZone["UTC"]
    deadline = @user.silenced_till.in_time_zone(timezone)
    locale = @user.effective_locale
    I18n.t(
      "system_messages.moderator_silence.date_with_timezone",
      locale:,
      date: I18n.l(deadline, format: :long, locale:),
      offset: deadline.formatted_offset,
    )
  end

  def notify_moderators
    return if !SiteSetting.notify_mods_when_user_silenced

    GroupMessage.create(
      Group[:moderators].name,
      @opts[:reason] ? :user_automatically_silenced_with_reason : :user_automatically_silenced,
      user: @user,
      limit_once_per: false,
      message_params: {
        reason: @opts[:reason],
      },
    )
  end
end
