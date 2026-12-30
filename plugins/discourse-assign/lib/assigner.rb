# frozen_string_literal: true

require "nokogiri"

require_relative "discourse_assign/assignment_permissions"

class ::Assigner
  def self.backfill_auto_assign
    staff_mention =
      User
        .where(id: DiscourseAssign::AssignmentPermissions.assignable_user_ids(nil))
        .pluck(:username)
        .map { |name| "p.cooked ILIKE '%mention%@#{name}%'" }
        .join(" OR ")

    sql = <<~SQL
      SELECT p.topic_id, MAX(post_number) post_number
        FROM posts p
        JOIN topics t ON t.id = p.topic_id
        LEFT JOIN assignments a ON a.target_id = p.topic_id AND a.target_type = 'Topic'
       WHERE p.user_id IN (SELECT id FROM users WHERE moderator OR admin)
         AND (#{staff_mention})
         AND a.assigned_to_id IS NULL
         AND NOT t.closed
         AND t.deleted_at IS NULL
       GROUP BY p.topic_id
    SQL

    puts
    assigned = 0

    ActiveRecord::Base
      .connection
      .raw_connection
      .exec(sql)
      .to_a
      .each do |row|
        post = Post.find_by(post_number: row["post_number"].to_i, topic_id: row["topic_id"].to_i)
        assigned += 1 if post && auto_assign(post)
        putc "."
      end

    puts
    puts "#{assigned} topics where automatically assigned to staff members"
  end

  def self.assigned_self?(text)
    return false if text.blank? || SiteSetting.assign_self_regex.blank?
    regex =
      begin
        Regexp.new(SiteSetting.assign_self_regex)
      rescue StandardError
        nil
      end
    !!(regex && text[regex])
  end

  def self.assigned_other?(text)
    return false if text.blank? || SiteSetting.assign_other_regex.blank?
    regex =
      begin
        Regexp.new(SiteSetting.assign_other_regex)
      rescue StandardError
        nil
      end
    !!(regex && text[regex])
  end

  def self.auto_assign(post, force: false)
    return unless SiteSetting.assigns_by_staff_mention

    if post.user && post.topic && post.user.can_assign?(post.topic)
      return if !force && post.topic.assignment.present?

      # remove quotes, oneboxes and code blocks
      doc = Nokogiri::HTML5.fragment(post.cooked)
      doc.css(".quote, .onebox, pre, code").remove
      text = doc.text.strip

      assign_other = assigned_other?(text) && mentioned_staff(post)
      assign_self = assigned_self?(text) && post.user
      return unless assign_other || assign_self

      if is_last_staff_post?(post)
        assigner = new(post.topic, post.user)
        if assign_other
          assigner.assign(assign_other, skip_small_action_post: true)
        elsif assign_self
          assigner.assign(assign_self, skip_small_action_post: true)
        end
      end
    end
  end

  def self.is_last_staff_post?(post)
    allowed_user_ids = DiscourseAssign::AssignmentPermissions.assignable_user_ids(post.topic)
    Post.where(topic_id: post.topic_id, user_id: allowed_user_ids).maximum(:post_number) ==
      post.post_number
  end

  def self.mentioned_staff(post)
    mentions = post.raw_mentions
    if mentions.present?
      User
        .human_users
        .where(id: DiscourseAssign::AssignmentPermissions.assignable_user_ids(post.topic))
        .where(username_lower: mentions.map(&:downcase))
        .first
    end
  end

  def self.failure_message(reason, assign_to)
    name = assign_to.is_a?(User) ? assign_to.username : assign_to&.name

    I18n.t(
      "discourse_assign.#{reason}",
      username: name,
      group: name,
      limit: SiteSetting.assign_max_assignments_per_topic,
      max: SiteSetting.max_assigned_topics,
      note_max: SiteSetting.max_post_length,
    )
  end

  def self.publish_topic_tracking_state(topic, user_id)
    if topic.private_message?
      MessageBus.publish("/private-messages/assigned", { topic_id: topic.id }, user_ids: [user_id])
    end
  end

  def initialize(target, user, assignment: :current, previous_recipients: nil)
    @assignment = assignment
    @previous_recipients = previous_recipients
    @assigned_by = user
    @target = target
  end

  def can_assign_to?(assign_to)
    return true if assign_to.is_a?(Group)
    return true if @assigned_by.id == assign_to.id
    return true if current_assignment&.active && current_assignment.assigned_to == assign_to

    assigned_total = Assignment.active.joins_with_topics.where(assigned_to: assign_to).count

    assigned_total < SiteSetting.max_assigned_topics
  end

  def can_be_assigned?(assign_to)
    if assign_to.is_a?(User)
      DiscourseAssign::AssignmentPermissions.assignable_user_ids(@target).exists?(id: assign_to.id)
    else
      DiscourseAssign::AssignmentPermissions.assignable_groups(
        @target,
        assigner: @assigned_by,
      ).exists?(id: assign_to.id)
    end
  end

  def topic_target?
    @topic_target ||= @target.is_a?(Topic)
  end

  def post_target?
    @post_target ||= @target.is_a?(Post)
  end

  def private_message_allowed_user_ids
    @private_message_allowed_user_ids ||= topic.all_allowed_users.pluck(:id)
  end

  def can_assignee_see_target?(assignee)
    if (topic_target? || post_target?) && topic.private_message? &&
         !private_message_allowed_user_ids.include?(assignee.id)
      return false
    end
    return assignee.guardian.can_see_topic?(@target) if topic_target?
    return assignee.guardian.can_see_post?(@target) if post_target?

    raise Discourse::InvalidAccess
  end

  def topic
    return @topic if @topic
    @topic = @target if topic_target?
    @topic = @target.topic if post_target?

    raise Discourse::InvalidParameters if !@topic
    @topic
  end

  def first_post
    topic.posts.where(post_number: 1).first
  end

  def assignee_eligibility_failure(assign_to)
    case
    when assign_to.is_a?(User) && !can_assignee_see_target?(assign_to)
      if topic.private_message?
        :forbidden_assignee_not_pm_participant
      else
        :forbidden_assignee_cant_see_topic
      end
    when assign_to.is_a?(Group) && assign_to.users.any? { |user| !can_assignee_see_target?(user) }
      if topic.private_message?
        :forbidden_group_assignee_not_pm_participant
      else
        :forbidden_group_assignee_cant_see_topic
      end
    when !can_be_assigned?(assign_to)
      assign_to.is_a?(User) ? :forbidden_assign_to : :forbidden_group_assign_to
    end
  end

  def forbidden_reasons(assign_to:, type:, note:, status:, allow_self_reassign:)
    existing_assignee = current_assignment&.active && current_assignment.assigned_to == assign_to
    eligibility_failure = assignee_eligibility_failure(assign_to) if !existing_assignee
    return eligibility_failure if eligibility_failure

    case
    when note.present? && note.length > SiteSetting.max_post_length
      :assignment_note_too_long
    when SiteSetting.enable_assign_status && status.present? &&
           !Assignment.statuses.include?(status)
      :invalid_assignment_status
    when !allow_self_reassign && already_assigned?(assign_to, type, note, status)
      assign_to.is_a?(User) ? :already_assigned : :group_already_assigned
    when Assignment.where(topic: topic, active: true).count >=
           SiteSetting.assign_max_assignments_per_topic && !reassign?
      :too_many_assigns_for_topic
    when !can_assign_to?(assign_to)
      :too_many_assigns
    end
  end

  def update_details(assign_to, note, status, skip_small_action_post: false, should_notify: true)
    case
    when current_assignment.note != note && current_assignment.status != status
      small_action_text = <<~TEXT
        Status: #{current_assignment.status} → #{status}

        #{note}
      TEXT
      change_type = "details"
    when current_assignment.note != note
      small_action_text = note
      change_type = "note"
    when current_assignment.status != status
      small_action_text = "#{current_assignment.status} → #{status}"
      change_type = "status"
    end

    current_assignment.update!(note: note, status: status)
    updated_assignment = current_assignment
    ActiveRecord.after_all_transactions_commit do
      queue_notification(updated_assignment) if should_notify
      DiscourseAssign::AssignmentPublisher.assigned(updated_assignment)

      # email is skipped, for now

      unless skip_small_action_post
        action_code = "#{change_type}_change"
        add_small_action_post(action_code, assign_to, small_action_text)
      end
    end

    { success: true }
  end

  def assigned_to?(assignee)
    assignee.present? && @target.reload_assignment&.active? && no_assignee_change?(assignee)
  end

  # Reuse a saved assignment without replacing its note or status.
  def assign_or_reactivate(assignee)
    return assign(assignee) unless assignee && no_assignee_change?(assignee)

    assignment = @target.assignment
    if assignment.active?
      reason = assignee_eligibility_failure(assignee)
      return reason ? { success: false, reason: } : { success: true }
    end

    unless guardian.can_assign?(@target)
      return { success: false, reason: :forbidden_assigner_not_allowed }
    end

    reason =
      forbidden_reasons(
        assign_to: assignee,
        type: assignment.assigned_to_type,
        note: assignment.note,
        status: assignment.status,
        allow_self_reassign: false,
      )
    return { success: false, reason: } if reason

    assignment.reactivate!
    { success: true }
  end

  def can_reassign_on_open?
    return true unless SiteSetting.reassign_on_open

    Assignment
      .inactive
      .where(topic:)
      .includes(:target, :assigned_to)
      .find_each
      .all? do |assignment|
        next true unless assignment.target

        assignment.assigned_to &&
          !Assigner.new(assignment.target, @assigned_by).assignee_eligibility_failure(
            assignment.assigned_to,
          )
      end
  end

  def assign(
    assign_to,
    note: nil,
    skip_small_action_post: false,
    status: nil,
    allow_self_reassign: false,
    should_notify: true,
    replace: true
  )
    return { success: false, reason: :no_assignee } if assign_to.blank?
    result = nil
    topic.with_lock do
      assign_to.lock! if assign_to.is_a?(User)
      @previous_recipients ||=
        Assignment
          .active
          .where(target: @target)
          .includes(:assigned_to)
          .flat_map(&:assigned_users)
          .map(&:id)
      if replace && topic_target? && Assignment.where(target: @target).count > 1
        allow_self_reassign ||= Assignment.active.where(target: @target).count > 1
        Assignment
          .where(target: @target)
          .where.not(assigned_to: assign_to)
          .find_each { |assignment| self.class.new(@target, @assigned_by, assignment:).unassign }
        @target.reset_assignment_cache
      end
      if topic_target? &&
           !(current_assignment&.active && current_assignment.assigned_to == assign_to) &&
           Assignment.active.where(target: @target).where.not(id: current_assignment&.id).exists?
        unless SiteSetting.assign_allow_multiple_topic_assignees
          return { success: false, reason: :multiple_assignments_disabled }
        end
        unless Assignment.multiple_assignments_ready?
          return { success: false, reason: :multiple_assignments_not_ready }
        end
      end
      result =
        assign_to_target(
          assign_to,
          note:,
          skip_small_action_post:,
          status:,
          allow_self_reassign:,
          should_notify:,
          replace:,
        )
      raise ActiveRecord::Rollback unless result[:success]
    end
    result
  end

  def assign_to_target(
    assign_to,
    note:,
    skip_small_action_post:,
    status:,
    allow_self_reassign:,
    should_notify:,
    replace:
  )
    return { success: false, reason: :no_assignee } if assign_to.blank?

    status = current_assignment.status if current_assignment && status.nil?

    assigned_to_type = assign_to.is_a?(User) ? "User" : "Group"

    if !guardian.can_assign?(@target)
      return { success: false, reason: :forbidden_assigner_not_allowed }
    end

    if topic.private_message? && SiteSetting.invite_on_assign
      group = assign_to.is_a?(Group)

      begin
        group ? invite_group(assign_to, should_notify) : invite_user(assign_to)
      rescue Discourse::InvalidAccess,
             Topic::NotAllowed,
             Topic::UserExists,
             RateLimiter::LimitExceeded
        reason =
          if group
            :forbidden_group_assignee_not_pm_participant
          else
            :forbidden_assignee_not_pm_participant
          end
        return { success: false, reason: }
      end
    end

    forbidden_reason =
      forbidden_reasons(
        assign_to: assign_to,
        type: assigned_to_type,
        note: note,
        status: status,
        allow_self_reassign: allow_self_reassign,
      )
    return { success: false, reason: forbidden_reason } if forbidden_reason

    if no_assignee_change?(assign_to) && details_change?(note, status)
      return(
        update_details(
          assign_to,
          note,
          status,
          skip_small_action_post: skip_small_action_post,
          should_notify: should_notify,
        )
      )
    end

    action_code = {}
    reassignment = replace && topic.assignment.present?
    action_code[:user] = reassignment ? "reassigned" : "assigned"
    action_code[:group] = reassignment ? "reassigned_group" : "assigned_group"

    skip_small_action_post =
      skip_small_action_post || (!allow_self_reassign && no_assignee_change?(assign_to))

    if current_assignment
      previous_assignment = current_assignment
      ActiveRecord.after_all_transactions_commit do
        Jobs.enqueue(
          :unassign_notification,
          topic_id: topic.id,
          assigned_to_id: previous_assignment.assigned_to_id,
          assigned_to_type: previous_assignment.assigned_to_type,
          assignment_id: previous_assignment.id,
        )
      end
      previous_assignment.destroy!
    end

    assignment =
      Assignment.create!(
        target: @target,
        assigned_to: assign_to,
        assigned_by_user: @assigned_by,
        topic: topic,
        note: note,
        status: status,
      )

    SilencedAssignment.create!(assignment_id: assignment.id) if !should_notify
    @target.reset_assignment_cache if topic_target?
    @target.association(:assignment).reset if post_target?

    ActiveRecord.after_all_transactions_commit do
      DiscourseAssign::AssignmentPublisher.refresh_topic(topic.id, assignment_id: assignment.id)
      queue_notification(assignment) if should_notify
      DiscourseAssign::AssignmentPublisher.assigned(assignment)

      if assignment.assigned_to_user?
        if !assign_to.user_option.do_nothing_when_assigned?
          notification_level =
            if assign_to.user_option.track_topic_when_assigned?
              TopicUser.notification_levels[:tracking]
            else
              TopicUser.notification_levels[:watching]
            end

          topic_user = TopicUser.find_by(user_id: assign_to.id, topic:)
          if !topic_user || topic_user.notification_level < notification_level
            notifications_reason_id = TopicUser.notification_reasons[:plugin_changed]
            TopicUser.change(assign_to.id, topic.id, notification_level:, notifications_reason_id:)
          end
        end

        queue_email(assignment) if should_notify && !@previous_recipients.include?(assign_to.id)
      end

      unless skip_small_action_post
        post_action_code = moderator_post_assign_action_code(assignment, action_code)
        add_small_action_post(post_action_code, assign_to, note)
      end

      # Create a webhook event
      if WebHook.active_web_hooks(:assigned).exists?
        assigned_to_type = :assigned
        payload = {
          type: assigned_to_type,
          topic_id: topic.id,
          topic_title: topic.title,
          assigned_by_id: @assigned_by.id,
          assigned_by_username: @assigned_by.username,
        }
        if assignment.assigned_to_user?
          payload.merge!({ assigned_to_id: assign_to.id, assigned_to_username: assign_to.username })
        else
          payload.merge!(
            { assigned_to_group_id: assign_to.id, assigned_to_group_name: assign_to.name },
          )
        end
        WebHook.enqueue_assign_hooks(assigned_to_type, payload.to_json)
      end

      DiscourseEvent.trigger(:assigned, assignment, acting_user: @assigned_by)
    end

    { success: true }
  end

  def any_assignments?
    Assignment.exists?(topic:)
  end

  def unassign_all
    raise Discourse::InvalidAccess unless guardian.can_assign?(topic)

    Assignment.transaction do
      # Inactive assignments would otherwise return when the topic or reply is restored.
      assignments = Assignment.where(topic:)
      assignments.inactive.destroy_all
      assignments
        .active
        .includes(:target, :assigned_to)
        .find_each do |assignment|
          if assignment.target && assignment.assigned_to
            Assigner.new(assignment.target, @assigned_by, assignment:).unassign
          else
            assignment.destroy!
          end
        end
      topic.reset_assignment_cache
    end
  end

  def unassign(silent: false, deactivate: false, reload_topic: true)
    topic.with_lock { unassign_target(silent:, deactivate:, reload_topic:) }
  end

  def unassign_target(silent:, deactivate:, reload_topic:)
    if topic_target? && @assignment == :current
      return(
        topic.with_lock do
          @target.assignments.reload.each do |assignment|
            self
              .class
              .new(@target, @assigned_by, assignment:)
              .unassign(silent:, deactivate:, reload_topic:)
          end
          @target.reset_assignment_cache
        end
      )
    end

    if assignment = current_assignment
      deactivate ? assignment.update!(active: false) : assignment.destroy!
      @target.reset_assignment_cache if topic_target?
      @target.association(:assignment).reset if post_target?

      ActiveRecord.after_all_transactions_commit do
        next if first_post.blank? || !assignment.assigned_to

        if reload_topic
          DiscourseAssign::AssignmentPublisher.refresh_topic(topic.id, assignment_id: assignment.id)
        end

        Jobs.enqueue(
          :unassign_notification,
          topic_id: topic.id,
          assigned_to_id: assignment.assigned_to.id,
          assigned_to_type: assignment.assigned_to_type,
          assignment_id: assignment.id,
        )

        assigned_to = assignment.assigned_to

        if SiteSetting.unassign_creates_tracking_post && !silent
          add_small_action_post(moderator_post_unassign_action_code(assignment), assigned_to, nil)
        end

        # Create a webhook event
        if WebHook.active_web_hooks(:unassigned).exists?
          type = :unassigned
          payload = {
            type: type,
            topic_id: topic.id,
            topic_title: topic.title,
            unassigned_by_id: @assigned_by.id,
            unassigned_by_username: @assigned_by.username,
          }
          if assignment.assigned_to_user?
            payload.merge!(
              { unassigned_to_id: assigned_to.id, unassigned_to_username: assigned_to.username },
            )
          else
            payload.merge!(
              {
                unassigned_to_group_id: assigned_to.id,
                unassigned_to_group_name: assigned_to.name,
              },
            )
          end
          WebHook.enqueue_assign_hooks(type, payload.to_json)
        end

        DiscourseEvent.trigger(:unassigned, assignment, acting_user: @assigned_by)

        DiscourseAssign::AssignmentPublisher.unassigned(assignment)
      end
    end
  end

  private

  def current_assignment
    @assignment == :current ? @target.assignment : @assignment
  end

  def invite_user(user)
    return if topic.all_allowed_users.exists?(id: user.id)

    guardian.ensure_can_invite_to!(topic)
    topic.invite(@assigned_by, user.username)
  end

  def invite_group(group, should_notify)
    return if topic.topic_allowed_groups.exists?(group_id: group.id)
    if topic
         .all_allowed_users
         .joins("RIGHT JOIN group_users ON group_users.user_id = users.id")
         .where("group_users.group_id = ? AND users.id IS NULL", group.id)
         .empty?
      return # all group members can already see the topic
    end

    guardian.ensure_can_invite_group_to_private_message!(group, topic)
    topic.invite_group(@assigned_by, group, should_notify: should_notify)
  end

  def guardian
    @guardian ||= Guardian.new(@assigned_by)
  end

  def queue_notification(assignment)
    Jobs.enqueue(:assign_notification, assignment_id: assignment.id)
  end

  def queue_email(assignment)
    assignee = assignment.assigned_to
    level = assignee.user_option.email_level_when_assigned || SiteSetting.assign_mailer

    return if level == AssignMailer.levels[:never]
    return if level == AssignMailer.levels[:different_users] && assignee == @assigned_by

    Jobs.enqueue(:send_assignment_email, assignment_id: assignment.id)
  end

  def small_action_username_or_name(assign_to)
    name = assign_to.name if assign_to.is_a?(Group) || SiteSetting.prioritize_full_name_in_ux
    { "action_code_who" => name || assign_to.username }
  end

  def add_small_action_post(action_code, assign_to, text)
    custom_fields = small_action_username_or_name(assign_to)
    custom_fields["action_code_who_id"] = assign_to.id if assign_to.is_a?(User)

    if post_target?
      custom_fields.merge!(
        { "action_code_path" => "/p/#{@target.id}", "action_code_post_id" => @target.id },
      )
    end

    topic.add_moderator_post(
      @assigned_by,
      text,
      bump: false,
      auto_track: false,
      post_type: SiteSetting.assigns_public ? Post.types[:small_action] : Post.types[:whisper],
      action_code: action_code,
      custom_fields: custom_fields,
    )
  end

  def moderator_post_assign_action_code(assignment, action_code)
    if assignment.target.is_a?(Post)
      # posts do not have to handle conditions of 'assign' or 'reassign'
      assignment.assigned_to_user? ? "assigned_to_post" : "assigned_group_to_post"
    elsif assignment.target.is_a?(Topic)
      assignment.assigned_to_user? ? "#{action_code[:user]}" : "#{action_code[:group]}"
    end
  end

  def moderator_post_unassign_action_code(assignment)
    suffix =
      if assignment.target.is_a?(Post)
        "_from_post"
      elsif assignment.target.is_a?(Topic)
        ""
      end
    return "unassigned#{suffix}" if assignment.assigned_to_user?
    "unassigned_group#{suffix}" if assignment.assigned_to_group?
  end

  def already_assigned?(assign_to, type, note, status)
    assignment_eq?(current_assignment, assign_to, type, note, status)
  end

  def reassign?
    current_assignment&.active
  end

  def no_assignee_change?(assignee)
    current_assignment&.assigned_to_id == assignee.id &&
      current_assignment&.assigned_to_type == assignee.class.name
  end

  def details_change?(note, status)
    current_assignment&.note != note || current_assignment&.status != status
  end

  def assignment_eq?(assignment, assign_to, type, note, status)
    return false if !assignment&.active
    return false if assignment.assigned_to_id != assign_to.id
    return false if assignment.assigned_to_type != type
    return false if assignment.note != note
    assignment.status == status || !status && assignment.status == Assignment.default_status
  end
end
