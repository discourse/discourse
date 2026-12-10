# frozen_string_literal: true

require_dependency "reviewable"

class ReviewableAiChatMessage < Reviewable
  include ReviewableActionBuilder

  def self.additional_args(params)
    ReviewableActionBuilder.penalty_args(params)
  end

  def self.action_aliases
    { agree_and_keep_hidden: :agree_and_delete, delete_and_agree: :agree_and_delete }
  end

  def self.score_to_silence_user
    sensitivity_score(SiteSetting.chat_silence_user_sensitivity, scale: 0.6)
  end

  def chat_message
    @chat_message ||= target || Chat::Message.with_deleted.find_by(id: target_id)
  end

  def chat_message_creator
    @chat_message_creator ||= chat_message.user
  end

  def flagged_by_user_ids
    @flagged_by_user_ids ||= reviewable_scores.map(&:user_id)
  end

  def post
    nil
  end

  def build_actions(actions, guardian, args)
    return unless pending?

    return build_action(actions, :ignore, icon: "up-right-from-square") if chat_message.blank?

    agree =
      actions.add_bundle("#{id}-agree", icon: "thumbs-up", label: "reviewables.actions.agree.title")

    if chat_message.deleted_at?
      build_action(actions, :agree_and_restore, icon: "far-eye", bundle: agree)
      build_action(
        actions,
        :agree_and_keep_deleted,
        icon: "far-eye-slash",
        bundle: agree,
        dsa_classification_required: true,
      )
    else
      build_action(
        actions,
        :agree_and_delete,
        icon: "trash-can",
        bundle: agree,
        dsa_classification_required: true,
      )
      build_action(actions, :agree_and_keep_message, icon: "far-eye", bundle: agree)
    end

    if guardian.can_suspend?(chat_message_creator)
      build_action(
        actions,
        :agree_and_suspend,
        icon: "ban",
        bundle: agree,
        client_action: "suspend",
        dsa_classification_required: true,
      )
      build_action(
        actions,
        :agree_and_silence,
        icon: "microphone-slash",
        bundle: agree,
        client_action: "silence",
        dsa_classification_required: true,
      )
    end

    disagree_bundle =
      actions.add_bundle(
        "#{id}-disagree",
        icon: "far-eye",
        label: "reviewables.actions.disagree_bundle.title",
      )

    if chat_message.deleted_at?
      build_action(actions, :disagree_and_restore, icon: "far-eye", bundle: disagree_bundle)
    else
      build_action(actions, :disagree, icon: "far-eye", bundle: disagree_bundle)
    end

    build_action(actions, :ignore, icon: "xmark", bundle: disagree_bundle)

    unless chat_message.deleted_at?
      build_action(
        actions,
        :delete_and_agree,
        icon: "trash-can",
        bundle: disagree_bundle,
        dsa_classification_required: true,
      )
    end
  end

  def perform_agree_and_keep_message(performed_by, args)
    agree
  end

  def perform_agree_and_restore(performed_by, args)
    agree { chat_message.recover! }
  end

  def perform_agree_and_suspend(performed_by, args)
    result = suspend_user(performed_by:, args:)
    return result unless result.success?

    agree { trash_message(performed_by) }
  end

  def perform_agree_and_silence(performed_by, args)
    result = silence_user(performed_by:, args:)
    return result unless result.success?

    agree { trash_message(performed_by) }
  end

  def perform_agree_and_delete(performed_by, args)
    agree do
      trash_message(performed_by)
      notify_chat_removal(performed_by:, args:)
    end
  end

  def perform_disagree_and_restore(performed_by, args)
    disagree { chat_message.recover! }
  end

  def perform_disagree(performed_by, args)
    disagree
  end

  def perform_ignore(performed_by, args)
    ignore
  end

  def perform_delete_and_ignore(performed_by, args)
    ignore { trash_message(performed_by) }
  end

  def perform_agree_and_keep_deleted(performed_by, args)
    agree { notify_chat_removal(performed_by:, args:, kept_removed: true) }
  end

  private

  def notify_chat_removal(performed_by:, args:, kept_removed: false)
    return unless performed_by.human? && performed_by.staff?
    return if args[:decision_automation] == :full

    user = chat_message_creator
    return if user.blank?

    channel = chat_message.chat_channel
    return if channel.blank?

    ModerationNotice.enqueue(
      user:,
      message_type:
        kept_removed ? "flagged_chat_message_kept_removed" : "flagged_chat_message_removed",
      post_action_type_id: nil,
      automated_flag: true,
      message_options: {
        **Dsa::AppealInstructions.message_options,
        community_rule: Dsa::ModerationGuideline.selected_rule(args[:dsa_classification]),
        raw_content: [
          chat_message.message,
          *chat_message.uploads.pluck(:original_filename),
        ].compact_blank.join("\n"),
        context_name: I18n.with_locale(user.effective_locale) { channel.title(user) },
        context_url: channel.url,
      },
    )
  end

  def trash_message(performed_by)
    chat_message.trash!(performed_by)
    Chat::Action::DestroyWatchedThreadNotifications.call([chat_message.id])
  end

  def dsa_statement_attributes(action_id:, result:, automated_detection:, automated_decision:)
    case action_id
    when :agree_and_delete, :delete_and_agree, :delete_and_ignore, :agree_and_keep_deleted,
         :agree_and_keep_hidden
      {
        decision_facts: "The chat message was flagged by an automated system and removed.",
        decision_visibility: ["DECISION_VISIBILITY_CONTENT_REMOVED"],
        content_type: ["CONTENT_TYPE_TEXT"],
        content_date: chat_message.created_at.to_date.iso8601,
        automated_detection: "Yes",
        automated_decision:,
      }
    when :agree_and_suspend
      user = target_created_by.reload

      {
        decision_facts:
          "The author of a chat message flagged by an automated system was suspended.",
        decision_account: "DECISION_ACCOUNT_SUSPENDED",
        content_type: ["CONTENT_TYPE_OTHER"],
        content_type_other: "User account",
        content_date: user.created_at.to_date.iso8601,
        end_date_account_restriction:
          (user.suspended_till.to_date.iso8601 unless user.suspended_forever?),
        automated_detection: "Yes",
        automated_decision:,
      }.compact
    when :agree_and_silence
      user = target_created_by.reload

      {
        decision_facts:
          "The author of a chat message flagged by an automated system had their ability to participate restricted.",
        decision_provision: "DECISION_PROVISION_PARTIAL_SUSPENSION",
        content_type: ["CONTENT_TYPE_OTHER"],
        content_type_other: "User account",
        content_date: user.created_at.to_date.iso8601,
        end_date_service_restriction:
          (user.silenced_till.to_date.iso8601 unless user.silenced_forever?),
        automated_detection: "Yes",
        automated_decision:,
      }.compact
    end
  end

  def agree
    yield if block_given?
    create_result(:success, :approved) do |result|
      result.update_flag_stats = { status: :agreed, user_ids: flagged_by_user_ids }
      result.recalculate_score = true
    end
  end

  def disagree
    yield if block_given?

    UserSilencer.unsilence(chat_message_creator)

    create_result(:success, :rejected) do |result|
      result.update_flag_stats = { status: :disagreed, user_ids: flagged_by_user_ids }
      result.recalculate_score = true
    end
  end

  def ignore
    yield if block_given?
    create_result(:success, :ignored) do |result|
      result.update_flag_stats = { status: :ignored, user_ids: flagged_by_user_ids }
    end
  end

  def build_action(
    actions,
    id,
    icon:,
    button_class: nil,
    bundle: nil,
    client_action: nil,
    confirm: false,
    dsa_classification_required: false
  )
    actions.add(id, bundle:, dsa_classification_required:) do |action|
      prefix = "reviewables.actions.#{id}"
      action.icon = icon
      action.button_class = button_class
      action.label = "chat.#{prefix}.title"
      action.description = "chat.#{prefix}.description"
      action.client_action = client_action
      action.confirm_message = "#{prefix}.confirm" if confirm
    end
  end
end

# == Schema Information
#
# Table name: reviewables
#
#  id                      :bigint           not null, primary key
#  force_review            :boolean          default(FALSE), not null
#  latest_score            :datetime
#  payload                 :json
#  potential_spam          :boolean          default(FALSE), not null
#  potentially_illegal     :boolean          default(FALSE)
#  reject_reason           :text
#  reviewable_by_moderator :boolean          default(FALSE), not null
#  score                   :float            default(0.0), not null
#  status                  :integer          default("pending"), not null
#  target_type             :string
#  type                    :string           not null
#  type_source             :string           default("unknown"), not null
#  version                 :integer          default(0), not null
#  created_at              :datetime         not null
#  updated_at              :datetime         not null
#  category_id             :integer
#  created_by_id           :integer          not null
#  target_created_by_id    :integer
#  target_id               :integer
#  topic_id                :integer
#
# Indexes
#
#  idx_reviewables_score_desc_created_at_desc                  (score DESC,created_at DESC)
#  index_reviewables_on_reviewable_by_group_id                 (reviewable_by_group_id)
#  index_reviewables_on_status_and_created_at                  (status,created_at)
#  index_reviewables_on_status_and_score                       (status,score)
#  index_reviewables_on_status_and_type                        (status,type)
#  index_reviewables_on_target_created_by_id                   (target_created_by_id)
#  index_reviewables_on_target_id_where_post_type_eq_post      (target_id) WHERE ((target_type)::text = 'Post'::text)
#  index_reviewables_on_topic_id_and_status_and_created_by_id  (topic_id,status,created_by_id)
#  index_reviewables_on_type_and_target_id                     (type,target_id) UNIQUE
#
