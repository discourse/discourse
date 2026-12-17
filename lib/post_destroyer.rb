# frozen_string_literal: true

#
# How a post is deleted is affected by who is performing the action.
# this class contains the logic to delete it.
#
class PostDestroyer
  TOPIC_CLOSED_BY_AUTHOR_DELETION = "topic_closed_by_author_deletion"
  IMMEDIATELY_WITHDRAWN = "immediately_withdrawn_by_author"
  AUTHOR_RECOVERY_REVOKED = "author_recovery_revoked"

  def self.destroy_old_hidden_posts
    Post
      .where(deleted_at: nil, hidden: true)
      .where("hidden_at < ?", 30.days.ago)
      .find_each do |post|
        PostDestroyer.new(
          Discourse.system_user,
          post,
          context: "Automatically destroyed hidden posts",
        ).destroy
      end
  end

  def self.destroy_stubs
    context = I18n.t("remove_posts_deleted_by_author")

    # exclude deleted topics and posts that are actively flagged
    Post
      .where(deleted_at: nil, user_deleted: true)
      .where(
        "NOT EXISTS (
            SELECT 1 FROM topics t
            WHERE t.deleted_at IS NOT NULL AND
                  t.id = posts.topic_id
        )",
      )
      .where("updated_at < ?", SiteSetting.delete_removed_posts_after.hours.ago)
      .where(
        "NOT EXISTS (
                  SELECT 1
                  FROM post_actions pa
                  WHERE pa.post_id = posts.id
                    AND pa.deleted_at IS NULL
                    AND pa.deferred_at IS NULL
                    AND pa.post_action_type_id IN (?)
              )",
        PostActionType.notify_flag_type_ids,
      )
      .find_each { |post| PostDestroyer.new(Discourse.system_user, post, context: context).destroy }
  end

  def self.delete_with_replies(
    performed_by,
    post,
    reviewable_id = nil,
    defer_reply_flags: true,
    message_options: {}
  )
    reply_ids = post.reply_ids(Guardian.new(performed_by), only_replies_to_single_post: false)
    replies = Post.where(id: reply_ids.map { |r| r[:id] })
    PostDestroyer.new(performed_by, post, reviewable_id: reviewable_id, message_options:).destroy

    options = { defer_flags: defer_reply_flags }
    if SiteSetting.notify_users_after_responses_deleted_on_flagged_post
      options.merge!({ reviewable_id: reviewable_id, notify_responders: true, parent_post: post })
      options[:message_options] = message_options if reviewable_id
    end
    replies.each { |reply| PostDestroyer.new(performed_by, reply, options).destroy }
  end

  def initialize(user, post, opts = {})
    @user = user
    @post = post
    @topic = post.topic || Topic.with_deleted.find_by(id: @post.topic_id)
    @opts = opts

    if user == Discourse.system_user && opts[:context].blank?
      Discourse.deprecate(<<~WARNING, drop_from: "3.6.0", output_in_test: true)
        Using PostDestroyer as system user without providing a context will be an error in future versions.
      WARNING
    end
  end

  def immediate_author_withdrawal?
    !permanent? && !@post.trashed? && !@post.user_deleted? && !can_moderate_this_topic? &&
      !post_is_reviewable? && can_immediately_delete_own_content?
  end

  def destroy
    delete_removed_posts_after =
      @opts[:delete_removed_posts_after] || SiteSetting.delete_removed_posts_after

    should_reset_bumped_at = @post.is_last_reply? && !@post.whisper?

    immediate_withdrawal_requested = immediate_author_withdrawal?

    if delete_removed_posts_after < 1 || post_is_reviewable? || can_moderate_this_topic? ||
         immediate_withdrawal_requested || permanent?
      return unless perform_delete(immediate_withdrawal_requested: immediate_withdrawal_requested)
    elsif @user.id == @post.user_id
      return if @post.user_deleted?

      mark_for_deletion(delete_removed_posts_after)
    end

    resolve_reviewables_for_author_deletion if @user.id == @post.user_id

    UserActionManager.post_destroyed(@post)

    DiscourseEvent.trigger(:post_destroyed, @post, @opts, @user)
    if WebHook.active_web_hooks(:post_destroyed).exists?
      payload = WebHook.generate_payload(:post, @post)
      WebHook.enqueue_post_hooks(:post_destroyed, @post, payload)
    end
    Jobs.enqueue(:sync_topic_user_bookmarked, topic_id: @topic.id) if @topic

    is_first_post = @post.is_first_post? && @topic
    if is_first_post
      UserProfile.remove_featured_topic_from_all_profiles(@topic)
      UserActionManager.topic_destroyed(@topic)
      DiscourseEvent.trigger(:topic_destroyed, @topic, @user)
      if WebHook.active_web_hooks(:topic_destroyed).exists?
        topic_view = TopicView.new(@topic, Discourse.system_user, skip_staff_action: true)
        topic_payload = WebHook.generate_payload(:topic, topic_view, WebHookTopicViewSerializer)
        WebHook.enqueue_topic_hooks(:topic_destroyed, @topic, topic_payload)
      end
      if SiteSetting.tos_topic_id == @topic.id || SiteSetting.privacy_topic_id == @topic.id
        Discourse.clear_urls!
      end
    end

    @topic.reset_bumped_at if should_reset_bumped_at
  end

  def recover
    if @post.trashed?
      recovered =
        Post.transaction do
          # Reload in place to invalidate cached fields and preserve object identity.
          @post.reload(lock: true)
          @post.set_preloaded_custom_fields(nil)
          @topic.reload
          @post.topic = @topic

          if @post.trashed?
            restore_post_state
            true
          else
            false
          end
        end

      return unless recovered
    else
      # Delayed author recovery revises the post and must not run inside
      # the soft-deletion recovery transaction.
      restore_post_state
    end

    @topic.update_statistics!
    Topic.publish_stats_to_clients!(@topic.id, :recovered)

    @topic.reset_bumped_at(@post) if @post.is_last_reply? && !@post.whisper?

    UserActionManager.post_created(@post)
    DiscourseEvent.trigger(:post_recovered, @post, @opts, @user)
    Jobs.enqueue(:sync_topic_user_bookmarked, topic_id: @topic.id) if @topic
    Jobs.enqueue(:notify_mailing_list_subscribers, post_id: @post.id)

    if @post.is_first_post?
      UserActionManager.topic_created(@topic)
      DiscourseEvent.trigger(:topic_recovered, @topic, @user)

      if @user.id != @post.user_id
        StaffActionLogger.new(@user).log_topic_delete_recover(
          @topic,
          "recover_topic",
          @opts.slice(:context),
        )
      end

      if SiteSetting.tos_topic_id == @topic.id || SiteSetting.privacy_topic_id == @topic.id
        Discourse.clear_urls!
      end
    else
      StaffActionLogger.new(@user).log_post_recover(@post) if @user.id != @post.user_id
    end
  end

  def staff_recovered
    immediately_withdrawn = @post.custom_fields.delete(IMMEDIATELY_WITHDRAWN)
    recovery_revoked = @post.custom_fields.delete(AUTHOR_RECOVERY_REVOKED)

    @post.save_custom_fields if immediately_withdrawn || recovery_revoked

    new_post_attrs = { user_deleted: false }
    new_post_attrs[:user_id] = Discourse::SYSTEM_USER_ID if !@post.user_id
    @post.update_columns(new_post_attrs)
    @post.recover!

    mark_topic_changed

    if @post.topic && !@post.topic.private_message?
      if author = @post.user
        if @post.is_first_post?
          author.user_stat.topic_count += 1
        else
          author.user_stat.post_count += 1
        end
        author.user_stat.save!
      end

      if @post.is_first_post?
        # Update stats of all people who replied
        update_post_counts(:increment)
      end
    end

    # skip also publishing topic stats because they weren't updated yet
    change_options = { skip_topic_stats: true }
    change_options[:immediately_withdrawn] = true if immediately_withdrawn
    DB.after_commit do
      @post.publish_change_to_clients!(:recovered, change_options)
      TopicTrackingState.publish_recover(@post.topic) if @post.topic && @post.is_first_post?
    end
  end

  # When a post is properly deleted. Well, it's still soft deleted, but it will no longer
  # show up in the topic
  # Permanent option allows to hard delete.
  def perform_delete(immediate_withdrawal_requested: immediate_author_withdrawal?)
    immediately_withdrawn = false
    # All posts in the topic must be force deleted if the first is force
    # deleted (except @post which is destroyed by current instance).
    if @topic && @post.is_first_post? && permanent?
      @topic.posts.with_deleted.find_each do |post|
        PostDestroyer.new(@user, post, @opts).destroy if post.id != @post.id
      end
    end

    deleted =
      Post.transaction do
        if immediate_withdrawal_requested ||
             (
               !permanent? && @user.id == @post.user_id && !can_moderate_this_topic? &&
                 !post_is_reviewable?
             )
          @post.reload(lock: true)
          @post.set_preloaded_custom_fields(nil)

          next false if @post.trashed?
        end

        if immediate_withdrawal_requested
          # Abort if the post has moved since the original eligibility check.
          next false unless @topic&.id == @post.topic_id

          @topic.reload(lock: true)
          @post.topic = @topic

          next false unless immediate_author_withdrawal?

          immediately_withdrawn = true
          @post.custom_fields[IMMEDIATELY_WITHDRAWN] = true
          @post.save_custom_fields
        end

        if permanent?
          @post.destroy!
        elsif immediately_withdrawn
          @post.trash!(@user, preserve_custom_notice: true)
        else
          @post.trash!(@user)
        end
        if @post.topic
          make_previous_post_the_last_one
          mark_topic_changed
          clear_user_posted_flag
        end

        trash_public_post_actions
        trash_revisions
        trash_user_actions
        remove_associated_replies
        remove_associated_notifications unless immediately_withdrawn

        if @user.id != @post.user_id && !@opts[:skip_staff_log]
          logger = StaffActionLogger.new(@user)

          if @post.topic && @post.is_first_post?
            logger.log_topic_delete_recover(
              @post.topic,
              permanent? ? "delete_topic_permanently" : "delete_topic",
              @opts.slice(:context, :reviewable_id),
            )
          else
            logger.log_post_deletion(
              @post,
              **@opts.slice(:context, :reviewable_id),
              permanent: permanent?,
            )
          end
        end

        if @topic && @post.is_first_post?
          permanent? ? @topic.destroy! : @topic.trash!(@user)
          PublishedPage.unpublish!(@user, @topic) if @topic.published_page
        end

        # Preserve incoming links and click history during reversible author withdrawal.
        TopicLink.where(link_post_id: @post.id).destroy_all unless immediately_withdrawn
        update_associated_category_latest_topic
        update_user_counts if !permanent?
        TopicUser.update_post_action_cache(post_id: @post.id)

        if permanent?
          if @post.topic && @post.is_first_post?
            UserHistory.where(topic_id: @post.topic.id).update_all(details: "(permanently deleted)")
          end
          UserHistory.where(post_id: @post.id).update_all(details: "(permanently deleted)")
        end

        DB.after_commit do
          Topic.reset_highest(@post.topic_id)

          handle_reviewable_after_deletion
        end

        true
      end

    return false unless deleted

    feature_users_in_the_topic if @post.topic
    if @post.topic
      if immediately_withdrawn
        DB.after_commit { @post.publish_change_to_clients!(:deleted, immediately_withdrawn: true) }
      else
        @post.publish_change_to_clients!(permanent? ? :destroyed : :deleted)
      end
    end
    if @post.topic && @post.post_number == 1
      TopicTrackingState.send(permanent? ? :publish_destroy : :publish_delete, @post.topic)
    end

    true
  end

  def permanent?
    @opts[:force_destroy] ||
      (@opts[:permanent] && @user == @post.user && @post.topic.private_message?)
  end

  # When a user 'deletes' their own post. We just change the text.
  def mark_for_deletion(delete_removed_posts_after = SiteSetting.delete_removed_posts_after)
    I18n.with_locale(SiteSetting.default_locale) do
      # don't call revise from within transaction, high risk of deadlock
      key =
        (
          if @post.is_first_post?
            "js.topic.deleted_by_author_simple"
          else
            "js.post.deleted_by_author_simple"
          end
        )
      @post.revise(
        @user,
        { raw: I18n.t(key) },
        force_new_version: true,
        deleting_post: true,
        skip_validations: true,
        bypass_slow_mode: true,
      )

      Post.transaction do
        @post.update_column(:user_deleted, true)
        @post.topic_links.each(&:destroy)

        if @post.is_first_post? && @post.topic.open?
          @post.topic.update_column(:closed, true)
          @post.upsert_custom_fields(TOPIC_CLOSED_BY_AUTHOR_DELETION => true)
        end
      end
    end
  end

  def user_recovered
    return unless @post.user_deleted?

    Post.transaction do
      @post.update_column(:user_deleted, false)
      @post.skip_unique_check = true

      if @post.is_first_post? && @post.custom_fields.delete(TOPIC_CLOSED_BY_AUTHOR_DELETION)
        @post.topic.update_column(:closed, false)
        @post.save_custom_fields
      end
    end

    # has internal transactions, if we nest then there are some very high risk deadlocks
    deletion_revision = @post.revisions.where(user_id: @post.user_id).last
    if deletion_revision&.number == @post.version && deletion_revision.modifications["raw"].present?
      @post.revise(
        @user,
        { raw: deletion_revision.modifications["raw"][0] },
        force_new_version: true,
        bypass_slow_mode: true,
        recovering_post: true,
        skip_validations: true,
      )
    end

    if @user.id == @post.user_id
      restore_reviewables_for_author_recovery(deletion_revision&.created_at)
    end
  end

  private

  def restore_post_state
    staff_recovery = (post_is_reviewable? || can_moderate_this_topic?) && @post.deleted_at.present?
    own_soft_delete_recovery = !staff_recovery && guardian.can_recover_own_soft_deleted_post?(@post)

    soft_delete_recovery = staff_recovery || own_soft_delete_recovery

    withdrawn_public_action_ids =
      if soft_delete_recovery && @post.custom_fields[IMMEDIATELY_WITHDRAWN]
        @post.custom_fields["deleted_public_actions"]
      end

    if @post.trashed? && @user.id == @post.user_id && @post.deleted_by_id == @user.id &&
         !soft_delete_recovery &&
         (
           @post.custom_fields[IMMEDIATELY_WITHDRAWN] ||
             @post.custom_fields[AUTHOR_RECOVERY_REVOKED]
         )
      raise Discourse::InvalidAccess
    end

    user_recovery = !soft_delete_recovery && (@user.staff? || @user.id == @post.user_id)

    author_deleted_at =
      if own_soft_delete_recovery ||
           (
             staff_recovery && @post.deleted_by_id == @post.user_id &&
               @post.custom_fields[IMMEDIATELY_WITHDRAWN]
           )
        @post.deleted_at
      end

    staff_recovered if soft_delete_recovery
    restore_reviewables_for_author_recovery(author_deleted_at) if author_deleted_at
    user_recovered if user_recovery

    @topic.update_column(:user_id, Discourse::SYSTEM_USER_ID) if !@topic.user_id
    if (soft_delete_recovery || user_recovery) && @post.is_first_post? && @post.deleted_at.nil?
      @topic.recover!(@user)
    end

    if withdrawn_public_action_ids.present?
      PostAction
        .where(
          post_id: @post.id,
          id: withdrawn_public_action_ids,
          post_action_type_id: PostActionType.types[:like],
        )
        .find_each { |post_action| UserActionManager.post_action_created(post_action) }
    end
  end

  def guardian
    @guardian ||= Guardian.new(@user)
  end

  def can_immediately_delete_own_content?
    return false unless @user.id == @post.user_id && guardian.in_own_content_deletion_group?
    return false unless guardian.can_delete_post_or_topic?(@post)

    # Preserve ordinary delayed topic deletion when immediate withdrawal is disabled.
    return false if SiteSetting.max_post_deletions_per_minute < 1
    return false if SiteSetting.max_post_deletions_per_day < 1

    # Preserve the published page and its URL during reversible author deletion.
    return false if @post.is_first_post? && @topic&.published_page

    # Keep topics accessible to pending scheduled topic actions.
    return false if @post.is_first_post? && @topic&.topic_timers&.exists?(deleted_at: nil)

    true
  end

  def can_moderate_this_topic?
    guardian.can_moderate_topic?(@topic) || guardian.can_delete_all_posts_and_topics?
  end

  def post_is_reviewable?
    return true if @user.staff?

    guardian.can_review_topic?(@topic) && Reviewable.exists?(target: @post)
  end

  # we need topics to change if ever a post in them is deleted or created
  # this ensures users relying on this information can keep unread tracking
  # working as desired
  def mark_topic_changed
    # make this as fast as possible, can bypass everything
    DB.exec(<<~SQL, updated_at: Time.now, id: @post.topic_id)
      UPDATE topics
      SET updated_at = :updated_at
      WHERE id = :id
    SQL
  end

  def make_previous_post_the_last_one
    last_post =
      Post
        .select(:created_at, :user_id, :post_number)
        .where("topic_id = ? and id <> ?", @post.topic_id, @post.id)
        .where.not(user_id: nil)
        .where.not(post_type: [Post.types[:whisper], Post.types[:small_action]])
        .order("created_at desc")
        .first

    if last_post.present?
      topic = @post.topic
      topic.last_posted_at = last_post.created_at
      topic.last_post_user_id = last_post.user_id
      topic.highest_post_number = last_post.post_number

      # we go via save here cause we need to run hooks
      topic.save!(validate: false)
    end
  end

  def clear_user_posted_flag
    unless Post.exists?(
             ["topic_id = ? and user_id = ? and id <> ?", @post.topic_id, @post.user_id, @post.id],
           )
      TopicUser.where(topic_id: @post.topic_id, user_id: @post.user_id).update_all "posted = false"
    end
  end

  def feature_users_in_the_topic
    Jobs.enqueue(:feature_topic_users, topic_id: @post.topic_id)
  end

  def post_action_type_view
    @post_action_type_view ||= PostActionTypeView.new
  end

  def trash_public_post_actions
    if public_post_actions = PostAction.publics.where(post_id: @post.id)
      public_post_actions.each { |pa| permanent? ? pa.destroy! : pa.trash!(@user) }

      return if permanent?

      @post.custom_fields["deleted_public_actions"] = public_post_actions.ids
      @post.save_custom_fields

      f = post_action_type_view.public_types.map { |k, _| ["#{k}_count", 0] }
      Post.with_deleted.where(id: @post.id).update_all(Hash[*f.flatten])
    end
  end

  def trash_revisions
    return unless permanent?
    @post.revisions.each(&:destroy!)
  end

  def agree(reviewable)
    notify_deletion(reviewable)
    result =
      reviewable.perform(
        @user,
        :agree_and_keep,
        post_was_deleted: true,
        guardian: Discourse.system_user.guardian,
      )
    reviewable.transition_to(result.transition_to, @user)
  end

  def ignore(reviewable)
    reviewable.perform_ignore_and_do_nothing(@user, post_was_deleted: true)
    reviewable.transition_to(:ignored, @user)
  end

  def handle_reviewable_after_deletion
    return if @user.id == @post.user_id

    if @opts[:reviewable_id]
      handle_explicit_reviewable
    elsif @post.reviewable_flag
      handle_post_reviewable_flag
    end
  end

  def handle_explicit_reviewable
    reviewable = Reviewable.find_by(id: @opts[:reviewable_id])
    return unless reviewable

    notify_deletion(
      reviewable,
      { notify_responders: @opts[:notify_responders], parent_post: @opts[:parent_post] },
    )

    return unless @post.reviewable_flag
    return unless SiteSetting.notify_users_after_responses_deleted_on_flagged_post
    return if @post.reviewable_flag.potentially_illegal?

    ignore(@post.reviewable_flag)
  end

  def handle_post_reviewable_flag
    return ignore(@post.reviewable_flag) if @opts[:defer_flags]
    return if @post.reviewable_flag.potentially_illegal?

    agree(@post.reviewable_flag)
  end

  def notify_deletion(reviewable, options = {})
    return if @post.user.blank?

    allowed_user = @user.human? && @user.staff?
    return unless allowed_user && rs = reviewable.reviewable_scores.order("created_at DESC").first

    # ReviewableScore#types is a superset of PostActionType#flag_types.
    # If the reviewable score type is not on the latter, it means it's not a flag by a user and
    #  must be an automated flag like `needs_approval`. There's no flag reason for these kind of types.
    return unless post_action_type_view.flag_types[rs.reviewable_score_type]

    notify_responders = options[:notify_responders]
    subject_post = notify_responders ? options[:parent_post] : @post
    message_options = @opts[:message_options] || {}
    if message_options[:community_rule] &&
         (reviewable.target_type != "Post" || reviewable.target_id != subject_post.id)
      message_options = message_options.except(:community_rule)
    end

    ModerationNotice.enqueue(
      user: @post.user,
      post_action_type_id: rs.reviewable_score_type,
      message_type:
        (
          if notify_responders
            "flags_agreed_and_post_deleted_for_responders"
          else
            "flags_agreed_and_post_deleted"
          end
        ),
      message_options: {
        **Dsa::AppealInstructions.message_options,
        flagged_post_raw_content: subject_post.raw,
        flagged_post_response_raw_content: @post.raw,
        url: subject_post.url,
        **message_options,
      },
    )
  end

  def trash_user_actions
    UserAction
      .where(target_post_id: @post.id)
      .each do |ua|
        row = {
          action_type: ua.action_type,
          user_id: ua.user_id,
          acting_user_id: ua.acting_user_id,
          target_topic_id: ua.target_topic_id,
          target_post_id: ua.target_post_id,
        }
        UserAction.remove_action!(row)
      end
  end

  def remove_associated_replies
    post_ids = PostReply.where(reply_post_id: @post.id).pluck(:post_id)

    if post_ids.present?
      PostReply.where(reply_post_id: @post.id).delete_all
      Post
        .with_deleted
        .where(id: post_ids)
        .each { |p| p.update_column :reply_count, p.replies.count }
    end
  end

  def remove_associated_notifications
    Notification.where(topic_id: @post.topic_id, post_number: @post.post_number).delete_all
  end

  def update_associated_category_latest_topic
    return unless @post.topic && @post.topic.category
    if @post.id != @post.topic.category.latest_post_id &&
         !(@post.is_first_post? && @post.topic_id == @post.topic.category.latest_topic_id)
      return
    end

    @post.topic.category.update_latest
  end

  def update_user_counts
    author = @post.user

    return unless author

    author.create_user_stat if author.user_stat.nil?

    if @post.created_at == author.user_stat.first_post_created_at
      author.user_stat.update!(
        first_post_created_at: author.posts.order("created_at ASC").first.try(:created_at),
      )
    end

    UserStatCountUpdater.decrement!(@post)

    if @post.created_at == author.last_posted_at
      author.update_column(
        :last_posted_at,
        author.posts.order("created_at DESC").first.try(:created_at),
      )
    end

    if @post.is_first_post? && @post.topic && !@post.topic.private_message?
      # Update stats of all people who replied
      update_post_counts(:decrement)
    end
  end

  def update_post_counts(operator)
    counts =
      Post
        .where(post_type: Post.types[:regular], topic_id: @post.topic_id)
        .where("post_number > 1")
        .group(:user_id)
        .count

    counts.each do |user_id, count|
      if user_stat = UserStat.where(user_id: user_id).first
        if operator == :decrement
          UserStatCountUpdater.set!(
            user_stat: user_stat,
            count: user_stat.post_count - count,
            count_column: :post_count,
          )
        else
          UserStatCountUpdater.set!(
            user_stat: user_stat,
            count: user_stat.post_count + count,
            count_column: :post_count,
          )
        end
      end
    end
  end

  def resolve_reviewables_for_author_deletion
    reviewables = Reviewable.where(target: @post, status: Reviewable.statuses[:pending])

    if user_penalized_for_post?
      reviewables.find_each do |reviewable|
        note = I18n.t("reviewables.post_deleted_by_author_after_penalty")
        next if reviewable.reviewable_notes.exists?(user: Discourse.system_user, content: note)

        reviewable.reviewable_notes.create!(user: Discourse.system_user, content: note)
      end
      return
    end

    reviewables.find_each { |reviewable| reviewable.transition_to(:ignored, Discourse.system_user) }
  end

  def user_penalized_for_post?
    return false unless @post.user.silenced? || @post.user.suspended?

    UserHistory.exists?(
      action: [UserHistory.actions[:silence_user], UserHistory.actions[:suspend_user]],
      post: @post,
    )
  end

  def restore_reviewables_for_author_recovery(user_deleted_at)
    reviewables = Reviewable.where(target: @post, status: Reviewable.statuses[:ignored])

    reviewables.each do |reviewable|
      restored_scores =
        reviewable
          .reviewable_scores
          .ignored
          .where(reviewed_by_id: Discourse::SYSTEM_USER_ID)
          .where("reviewed_at >= ?", user_deleted_at || @post.created_at)
          .update_all(
            status: ReviewableScore.statuses[:pending],
            reviewed_by_id: nil,
            reviewed_at: nil,
          )
      next if restored_scores.zero?

      note =
        if @user.id == @post.user_id
          I18n.t("reviewables.post_restored_by_author")
        else
          I18n.t("reviewables.post_restored_after_author_withdrawal")
        end

      reviewable.reviewable_notes.create!(user: Discourse.system_user, content: note)

      reviewable.transition_to(:pending, Discourse.system_user)
    end
  end
end
