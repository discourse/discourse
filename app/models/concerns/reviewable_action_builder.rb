# frozen_string_literal: true

module ReviewableActionBuilder
  extend ActiveSupport::Concern

  class << self
    def penalty_args(params)
      {
        reason: params[:reason],
        reason_key: params[:reason_key],
        message: params[:message],
        suspend_until: params[:suspend_until],
        silenced_till: params[:silenced_till],
        post_action: params[:post_action],
        post_edit: params[:post_edit],
        other_user_ids: params[:other_user_ids],
      }
    end
  end

  attr_accessor :actions, :guardian, :action_args

  def build_actions(actions, guardian, args)
    @actions = actions
    @guardian = guardian
    @action_args = args

    # For backward compatibility with plugins that override build_legacy_combined_actions
    if respond_to?(:build_legacy_combined_actions)
      build_legacy_combined_actions(actions, guardian, args)
    else
      build_combined_actions(actions, guardian, args)
    end
  end

  def build_combined_actions(actions, guardian, args)
    raise NotImplementedError, "Including class must implement #build_combined_actions"
  end

  def build_bundle(id, label, bundle_actions = {}, source: nil)
    bundle = @actions.add_bundle(id, label:)
    bundle_actions.each do |action_id, action_params|
      build_action(@actions, action_id, bundle:, **action_params || {}, source:)
    end
    bundle
  end

  def build_action(
    actions,
    id,
    icon: nil,
    label: nil,
    translation_prefix: nil,
    button_class: nil,
    bundle: nil,
    client_action: nil,
    confirm: false,
    require_reject_reason: false,
    secondary: false,
    dsa_classification_required: false,
    source: nil
  )
    actions.add(id, bundle:, secondary:, dsa_classification_required:) do |action|
      source ||= type_source
      prefix = translation_prefix
      unless prefix
        prefix = "reviewables.actions.#{id}"
        prefix = "#{source.underscore}.#{prefix}" unless source == "core"
      end

      action.icon = icon if icon
      action.button_class = button_class if button_class
      action.label = label || "#{prefix}.title"
      action.description = "#{prefix}.description"
      action.client_action = client_action if client_action
      if confirm
        action.confirm_message = "#{prefix}.confirm"
        action.confirm_title = "#{prefix}.confirm_title"
        action.confirm_destructive = true if confirm == :destructive
      end
      action.completed_message = "#{prefix}.complete"
      action.require_reject_reason = require_reject_reason
      action.penalty_effect = penalty_effect_for(id)
    end
  end

  def penalty_effect_for(_action_id)
    nil
  end

  def build_penalty_actions(
    actions,
    bundle:,
    silence:,
    suspend:,
    silence_options: {},
    suspend_options: {},
    user: target_user,
    dsa_classification_required: false
  )
    return if user.blank? || !guardian.can_suspend?(user)

    if !user.silenced?
      build_action(
        actions,
        silence,
        icon: "microphone-slash",
        bundle:,
        client_action: "silence",
        dsa_classification_required:,
        **silence_options,
      )
    end

    if !user.suspended?
      build_action(
        actions,
        suspend,
        icon: "ban",
        bundle:,
        client_action: "suspend",
        dsa_classification_required:,
        **suspend_options,
      )
    end
  end

  def perform_delete_user(performed_by, args, &)
    delete_user(target_user, delete_opts, performed_by, args:, &)
  end

  def perform_delete_and_block_user(performed_by, args, &)
    delete_options = delete_opts
    delete_options.merge!(block_email: true, block_ip: true) if Rails.env.production?

    delete_user(target_user, delete_options, performed_by, args:, &)
  end

  def perform_delete_post(performed_by, _args)
    PostDestroyer.new(performed_by, target_post, reviewable_id: id).destroy
    create_result(:success, :rejected, [created_by_id], false)
  end

  def perform_hide_post(performed_by, _args)
    target_post.hide!(PostActionType.types[:inappropriate])
    create_result(:success, :rejected, [created_by_id], false)
  end

  def perform_unhide_post(performed_by, _args)
    target_post.acting_user = performed_by
    target_post.unhide!
    create_result(:success, :approved, [created_by_id], false)
  end

  def perform_restore_post(performed_by, _args)
    PostDestroyer.new(performed_by, target_post).recover
    create_result(:success, :approved, [created_by_id], false)
  end

  def perform_edit_post(performed_by, _args)
    # This is handled client-side, just transition the state
    create_result(:success, :approved, [created_by_id], false)
  end

  def suspend_user(performed_by:, args:)
    perform_penalty(performed_by:, args:, penalty_type: "suspend")
  end

  def silence_user(performed_by:, args:)
    perform_penalty(performed_by:, args:, penalty_type: "silence")
  end

  private

  def notify_content_removal(performed_by:, args:, user:, message_type:, content_type:)
    return unless performed_by.human? && performed_by.staff?
    return if args[:take_action] || args[:decision_automation] == :full || user.blank?

    message_options = yield
    return unless message_options

    ModerationNotice.enqueue(
      user:,
      message_type:,
      content_type:,
      post_action_type_id: reviewable_scores.order(created_at: :desc).first&.reviewable_score_type,
      message_options: {
        **message_options,
        **Dsa::AppealInstructions.message_options,
        community_rule: Dsa::ModerationGuideline.selected_rule(args[:dsa_classification]),
        from_system: true,
      },
    )
  end

  def moderation_action(performed_by:, args:)
    ReviewableModerationActions.new(
      post:,
      reviewable_id: id,
      performed_by:,
      classification: args[:dsa_classification],
    )
  end

  def account_penalty_statement_attributes(action_id:, automated_detection:, automated_decision:)
    return if %i[suspend_user silence_user].exclude?(action_id)

    user = target_user.reload
    decision =
      if action_id == :suspend_user
        {
          decision_facts: "The reviewed account was suspended.",
          decision_account: "DECISION_ACCOUNT_SUSPENDED",
          end_date_account_restriction:
            (user.suspended_till.to_date.iso8601 unless user.suspended_forever?),
        }
      else
        {
          decision_facts: "The reviewed account had its ability to participate restricted.",
          decision_provision: "DECISION_PROVISION_PARTIAL_SUSPENSION",
          end_date_service_restriction:
            (user.silenced_till.to_date.iso8601 unless user.silenced_forever?),
        }
      end
    decision.compact.merge(
      content_type: ["CONTENT_TYPE_OTHER"],
      content_type_other: "User account",
      content_date: user.created_at.to_date.iso8601,
      automated_detection:,
      automated_decision:,
    )
  end

  def perform_penalty(performed_by:, args:, penalty_type:)
    guardian = args[:guardian] || Guardian.new(performed_by)
    service = penalty_type == "suspend" ? User::Suspend : User::Silence
    result = create_result(:failure)
    result.errors = ActiveModel::Errors.new(self)
    penalty_params =
      args.merge(
        user_id: target_user&.id,
        post_id: target_type == "Post" ? target_id : target.try(:post_id),
        reviewable_id: id,
      )

    community_rule = Dsa::ModerationGuideline.selected_rule(args[:dsa_classification])

    service.call(
      guardian:,
      params: penalty_params,
      options: {
        raise_on_failure: true,
        community_rule:,
      },
    ) do
      on_success { result = create_result(:success) }
      on_failed_contract { |contract| result.errors = contract.errors }
      on_model_not_found(:user) { raise Discourse::NotFound }
      on_failed_policy(:can_suspend_all_users) { raise Discourse::InvalidAccess }
      on_failed_policy(:can_silence_all_users) { raise Discourse::InvalidAccess }
      on_failed_policy(:not_suspended_already) { |policy| result.errors.add(:base, policy.reason) }
      on_failed_policy(:not_silenced_already) { |policy| result.errors.add(:base, policy.reason) }
    end
    result
  end

  # Options for deleting a user, used by perform_delete_user and perform_delete_and_block_user.
  def delete_opts
    {
      delete_posts: true,
      prepare_for_destroy: true,
      block_urls: true,
      delete_as_spammer: true,
      context: "review",
    }
  end

  def delete_user(user, delete_options, performed_by, args:)
    create_result(:success, :rejected, [], false) do |result|
      if user
        email = user.email
        community_rule = Dsa::ModerationGuideline.selected_rule(args[:dsa_classification])
        destroyer = UserDestroyer.new(performed_by)
        destroyer.destroy(user, delete_options.merge(reviewable_id: id))
        mail_options = community_rule ? { community_rule: } : {}
        message = UserNotifications.account_deleted(email, self, **mail_options)
        Email::Sender.new(message, :account_deleted).send

        result.deleted_user = user
        result.remove_reviewable_ids |= destroyer.removed_reviewable_ids
        result.affected_reviewable_ids |= destroyer.removed_reviewable_ids - [id]
      end
      yield result if block_given?
    end
  end

  def map_reviewable_status_to_flag_status(status)
    case status
    when :approved
      :agreed
    when :rejected
      :disagreed
    else
      status
    end
  end

  # Create a result object.
  #
  # @param status [Symbol] The status of the result.
  # @param transition_to [Symbol] The state to transition to.
  # @param recalculate_score [Boolean] Whether to recalculate the score.
  # @yield [result] The result object.
  #
  # @return [Reviewable::PerformResult] The created result object.
  def create_result(status, transition_to = nil, flagging_user_ids = [], recalculate_score = true)
    result = Reviewable::PerformResult.new(self, status)
    result.transition_to = transition_to
    if flagging_user_ids.any? && target_post
      result.update_flag_stats = {
        status: map_reviewable_status_to_flag_status(transition_to),
        user_ids: flagging_user_ids,
      }
      result.recalculate_score = recalculate_score
    end
    yield result if block_given?
    result
  end
end
