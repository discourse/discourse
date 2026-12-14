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

    recent = Post.where(user_id: @user.id).where("created_at > ?", 24.hours.ago)
    recent = recent.where("NOT hidden OR post_number = 1")
    loop do
      busy = nil
      Post.transaction(requires_new: true) do
        Post.uncached do
          post_ids, busy = lock_available(recent)
          raise ActiveRecord::Rollback if busy
          next if post_ids.empty?

          topic_ids = affected_topic_ids(post_ids)
          _, busy = lock_available(Topic.with_deleted.where(id: topic_ids))
          raise ActiveRecord::Rollback if busy

          DiscourseEvent.trigger(:before_bulk_post_hidden, topic_ids) if post_ids.size > 1
          hide_recent_posts(post_ids)
        end
      end
      break unless busy

      # Moves lock topics first and individual hides lock posts first. Wait only after
      # releasing both sets of locks, then recheck where the posts are.
      Post.transaction(requires_new: true) do
        busy.lock.pick(:id)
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

  def affected_topic_ids(post_ids)
    # A move may have completed while we waited. Hide handlers can affect both topics.
    previous = MovedPost.where(new_post_id: post_ids).where("old_post_id = new_post_id")
    Post.where(id: post_ids).pluck(:topic_id) | previous.pluck(:old_topic_id)
  end

  def lock_available(records)
    locked_ids = records.order(:id).lock("FOR UPDATE SKIP LOCKED").pluck(:id)
    skipped_id = records.where.not(id: locked_ids).pick(:id)
    [locked_ids, skipped_id && records.where(id: skipped_id)]
  end

  def hide_recent_posts(post_ids)
    # A reply can move before post_hidden runs. Dispatch the post as it was when hidden.
    newly_hidden_posts =
      DB.query_hash(
        <<~SQL,
          UPDATE posts
          SET hidden = true, hidden_reason_id = COALESCE(hidden_reason_id, :reason_id)
          WHERE id IN (:post_ids) AND NOT hidden
          RETURNING posts.*
        SQL
        post_ids: post_ids,
        reason_id: Post.hidden_reasons[:new_user_spam_threshold_reached],
      )
    topic_ids = Post.where(id: post_ids, post_number: 1).pluck(:topic_id)
    unless topic_ids.empty?
      Topic.where(id: topic_ids).update_all(visible: false, excerpt: nil)
      TopicLocalization.where(topic_id: topic_ids).update_all(excerpt: nil)
      CategoryFeaturedTopic.where(topic_id: topic_ids).delete_all
    end

    newly_hidden_posts.each do |attributes|
      DiscourseEvent.trigger(:post_hidden, Post.instantiate(attributes))
    end
  end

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
