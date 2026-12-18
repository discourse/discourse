# frozen_string_literal: true

class ReviewableQueuedPost < Reviewable
  include ReviewableActionBuilder

  MAX_REVISE_FIELD_LENGTH = 2000

  def self.action_aliases
    { discard_post: :reject_post, delete_user_block: :delete_and_block_user }
  end

  def self.approval_style?
    true
  end

  after_create do
    # Backwards compatibility, new code should listen for `reviewable_created`
    DiscourseEvent.trigger(:queued_post_created, self)
  end

  after_save do
    if saved_change_to_payload? && status.to_sym == :pending && payload&.[]("raw").present?
      upload_ids = Upload.extract_upload_ids(payload["raw"])
      UploadReference.ensure_exist!(upload_ids: upload_ids, target: self)
    end
  end

  after_commit :compute_user_stats, only: %i[create update]

  def cooked
    raw = payload&.[]("raw")
    return if raw.nil?

    PrettyText.cook(raw)
  rescue MiniRacer::Error, ArgumentError => e
    Discourse.warn_exception(e, message: "Failed to cook queued post #{id}")
    "<pre>#{ERB::Util.html_escape(raw)}</pre>"
  end

  def self.additional_args(params)
    args = ReviewableActionBuilder.penalty_args(params)
    return args if params[:revise_reason].blank?

    args.merge(
      revise_reason: params[:revise_reason],
      revise_feedback: params[:revise_feedback],
      revise_custom_reason: params[:revise_custom_reason],
    )
  end

  def build_combined_actions(actions, guardian, args)
    consistent_answers = Reviewable.consistent_answers_for?(guardian)
    build_approve_action(actions, consistent_answers:) if !consistent_answers

    if pending?
      if consistent_answers
        deny_label =
          topic_id ? "reviewables.actions.deny_post.title" : "reviewables.actions.deny_topic.title"
      end
      reject_bundle =
        actions.add_bundle(
          "#{id}-reject-post",
          label: deny_label || "reviewables.actions.reject_post_bundle.title",
        )

      build_action(actions, :reject_post, bundle: reject_bundle, label: deny_label, icon: "xmark")
      if target_created_by.present?
        build_action(actions, :revise_and_reject_post, bundle: reject_bundle, icon: "envelope")
      end

      build_penalty_actions(
        actions,
        bundle: reject_bundle,
        silence: :reject_and_silence,
        suspend: :reject_and_suspend,
        dsa_classification_required: true,
      )

      if guardian.can_delete_user?(target_created_by)
        delete_user_actions(actions, reject_bundle, dsa_classification_required: true)
      end
    end

    build_approve_action(actions, consistent_answers:) if consistent_answers

    build_action(actions, :delete) if pending? && guardian.can_delete?(self)
  end

  def build_editable_fields(fields, guardian, args)
    if pending?
      # We can edit category / title if it's a new topic
      if topic_id.blank?
        fields.add("payload.title", :text)

        # Only staff can edit category for now, since in theory a category group reviewer could
        # post in a category they don't have access to.
        fields.add("category_id", :category) if guardian.is_staff?

        fields.add("payload.tags", :tags)
      end

      fields.add("payload.raw", :editor)
    end
  end

  def create_options
    result = payload.symbolize_keys
    result[:cooking_options].symbolize_keys! if result[:cooking_options]
    result[:topic_id] = topic_id if topic_id
    result[:category] = category_id if category_id
    if result[:tags].present? && !result[:tags].is_a?(Array)
      raise Discourse::InvalidParameters.new(:tags)
    end
    if result[:tags].is_a?(Array)
      result[:tags] = result[:tags].map { |t| t.is_a?(Hash) ? t["name"] : t }
    end
    result
  end

  def update_fields(params, performed_by, version: nil)
    if params.present? && !performed_by.guardian.is_admin?
      guardian = performed_by.guardian
      raise Discourse::InvalidAccess if !can_review_target?(guardian)
      target_category_id = params[:category_id] || params["category_id"]
      if target_category_id.present? && !guardian.can_move_topic_to_category?(target_category_id)
        raise Discourse::InvalidAccess
      end

      adjusted_params = validate_reviewer_tag_edits(params, performed_by, target_category_id)
      return false unless adjusted_params
      params = adjusted_params
    end

    super(params, performed_by, version:)
  end

  def validate_reviewer_tag_edits(params, performed_by, target_category_id)
    payload_key =
      if params.respond_to?(:key?)
        if params.key?(:payload)
          :payload
        elsif params.key?("payload")
          "payload"
        end
      end
    payload_params = payload_key ? params[payload_key] : nil
    tags_key =
      if payload_params.respond_to?(:key?)
        if payload_params.key?("tags")
          "tags"
        elsif payload_params.key?(:tags)
          :tags
        end
      end
    return params unless tags_key

    guardian = performed_by.guardian
    submitted = Array(payload_params[tags_key]).compact_blank
    resolved_input = DiscourseTagging.resolve_tag_input_names(submitted, guardian, strict: true)
    if resolved_input.nil?
      errors.add(:base, I18n.t("tags.restricted_tag_disallowed_without_names"))
      return false
    end
    direct_db_map = Tag.where_name(resolved_input).pluck(:name).index_by(&:downcase)
    cleaned_input =
      resolved_input
        .filter_map do |name|
          direct_db_map[name.downcase] || DiscourseTagging.clean_tag(name).presence
        end
        .uniq
    existing_db_map = Tag.where_name(cleaned_input).pluck(:name).index_by(&:downcase)
    normalized_input = cleaned_input.map { |n| existing_db_map[n.downcase] || n }.uniq

    resolved_submitted, inaccessible =
      DiscourseTagging.resolve_visible_synonyms(normalized_input, guardian)
    if inaccessible.present?
      errors.add(:base, I18n.t("tags.restricted_tag_disallowed_without_names"))
      return false
    end

    existing_raw =
      Array(payload&.[]("tags")).filter_map { |t| t.is_a?(Hash) ? (t["name"] || t[:name]) : t }
    existing_db_names = Tag.where_name(existing_raw).pluck(:name)
    visible_existing_db_names =
      DiscourseTagging.visible_tags(guardian).where_name(existing_db_names).pluck(:name)
    invisible_existing_names =
      existing_raw.select do |name|
        existing_db_names.any? { |n| n.casecmp?(name) } &&
          visible_existing_db_names.none? { |v| v.casecmp?(name) }
      end
    visible_existing_names = existing_raw - invisible_existing_names
    visible_canonical, = DiscourseTagging.resolve_visible_synonyms(visible_existing_names, guardian)
    visible_canonical_set = visible_canonical.map(&:downcase).to_set

    added = resolved_submitted.reject { |name| visible_canonical_set.include?(name.downcase) }
    if added.present?
      if !guardian.can_create_tag? && Tag.where_name(added).count < added.size
        errors.add(:base, I18n.t("tags.restricted_tag_disallowed_without_names"))
        return false
      end

      target_category =
        target_category_id.present? ? Category.find_by(id: target_category_id) : category
      preview_topic = Topic.new(category: target_category, user: performed_by)
      category_ok =
        DiscourseTagging.validate_category_restricted_tags(
          guardian,
          preview_topic,
          target_category,
          added,
        )
      selection =
        DiscourseTagging::TagSelection.new(
          topic: preview_topic,
          guardian:,
          category: target_category,
          tags: added,
          check_requirements: false,
          unlimited: true,
        )
      unless category_ok && selection.valid?
        preview_topic.errors.full_messages.each { |msg| errors.add(:base, msg) }
        return false
      end
    end

    updated_payload = payload_params.dup
    updated_payload[tags_key] = resolved_submitted + invisible_existing_names
    updated_params = params.dup
    updated_params[payload_key] = updated_payload
    updated_params
  end

  def perform_approve_post(performed_by, args)
    created_post = nil
    opts =
      create_options.merge(
        skip_validations: true,
        skip_jobs: true,
        skip_events: true,
        skip_guardian: true,
        reviewed_queued_post: true,
      )
    opts.merge!(guardian: Guardian.new(performed_by)) if performed_by.staff?

    creator = PostCreator.new(target_created_by, opts)
    created_post = creator.create

    unless created_post && creator.errors.blank?
      return create_result(:failure) { |r| r.errors = creator.errors }
    end

    self.target = created_post
    self.topic_id = created_post.topic_id if topic_id.nil?
    save

    if target_created_by.silenced? &&
         (
           performed_by.guardian.can_unsilence_user?(target_created_by) ||
             auto_silenced_for_this_reviewable?
         )
      UserSilencer.unsilence(target_created_by, performed_by, reviewable_id: id)
    end

    if performed_by.staff?
      StaffActionLogger.new(performed_by).log_post_approved(created_post, reviewable_id: id)
    end

    # Backwards compatibility, new code should listen for `reviewable_transitioned_to`
    DiscourseEvent.trigger(:approved_post, self, created_post)

    Notification.create!(
      notification_type: Notification.types[:post_approved],
      user_id: target_created_by.id,
      data: { post_url: created_post.url }.to_json,
      topic_id: created_post.topic_id,
      post_number: created_post.post_number,
    )

    create_result(:success, :approved) do |result|
      result.created_post = created_post

      # Do sidekiq work outside of the transaction
      result.after_commit = -> do
        creator.enqueue_jobs
        creator.trigger_after_events
      end
    end
  end

  def perform_approve_post_closed(performed_by, args)
    perform_approve_post(performed_by, args)
  end

  def perform_reject_and_suspend(performed_by, args)
    result = suspend_user(performed_by:, args:)
    return result unless result.success?

    perform_reject_post(performed_by, args)
  end

  def perform_reject_and_silence(performed_by, args)
    result = silence_user(performed_by:, args:)
    return result unless result.success?

    perform_reject_post(performed_by, args)
  end

  def perform_reject_post(performed_by, args)
    # Backwards compatibility, new code should listen for `reviewable_transitioned_to`
    DiscourseEvent.trigger(:rejected_post, self)

    StaffActionLogger.new(performed_by).log_post_rejected(self, DateTime.now) if performed_by.staff?

    create_result(:success, :rejected)
  end

  def perform_revise_and_reject_post(performed_by, args)
    # The feedback PM skips post validations, so these must be bounded here.
    %i[revise_reason revise_feedback revise_custom_reason].each do |key|
      raise Discourse::InvalidParameters.new(key) if args[key].to_s.length > MAX_REVISE_FIELD_LENGTH
    end

    has_contact_user = SiteSetting.site_contact_username.present?
    is_new_topic = topic.blank?

    edit_instructions_key =
      if is_new_topic && has_contact_user
        "system_messages.reviewable_queued_post_revise_and_reject_edit_topic"
      elsif is_new_topic
        "system_messages.reviewable_queued_post_revise_and_reject_edit_topic_no_reply"
      elsif has_contact_user
        "system_messages.reviewable_queued_post_revise_and_reject_edit_post"
      else
        "system_messages.reviewable_queued_post_revise_and_reject_edit_post_no_reply"
      end

    pm_translation_args = {
      **Dsa::AppealInstructions.message_options,
      topic_title: topic&.title || payload["title"],
      topic_url: topic&.url,
      reason: args[:revise_custom_reason].presence || args[:revise_reason],
      feedback: args[:revise_feedback],
      original_post: payload["raw"],
      site_name: SiteSetting.title,
      edit_instructions: I18n.t(edit_instructions_key, locale: target_created_by.effective_locale),
    }

    SystemMessage.create(
      target_created_by,
      (
        if is_new_topic
          :reviewable_queued_post_revise_and_reject_new_topic
        else
          :reviewable_queued_post_revise_and_reject
        end
      ),
      pm_translation_args,
    )
    StaffActionLogger.new(performed_by).log_post_rejected(self, DateTime.now) if performed_by.staff?
    create_result(:success, :rejected)
  end

  def perform_delete(performed_by, args)
    create_result(:success, :deleted)
  end

  def perform_delete_user(performed_by, args)
    super.tap { update_column(:target_created_by_id, nil) }
  end

  def perform_delete_and_block_user(performed_by, args)
    super.tap { update_column(:target_created_by_id, nil) }
  end

  private

  def build_approve_action(actions, consistent_answers:)
    return if approved?

    if consistent_answers
      label =
        if pending? && !topic_id
          "reviewables.actions.approve_topic.title"
        else
          "reviewables.actions.approve_post.action_title"
        end
    end

    if topic&.closed?
      build_action(actions, :approve_post_closed, icon: "check", label:, confirm: true)
    elsif target_created_by.present?
      build_action(actions, :approve_post, icon: "check", label:)
    end
  end

  def dsa_statement_attributes(action_id:, result:, automated_detection:, automated_decision:)
    case action_id
    when :reject_and_suspend
      user = target_created_by.reload

      {
        decision_facts: "The author of a post held for approval was suspended.",
        decision_account: "DECISION_ACCOUNT_SUSPENDED",
        content_type: ["CONTENT_TYPE_OTHER"],
        content_type_other: "User account",
        content_date: user.created_at.to_date.iso8601,
        end_date_account_restriction:
          (user.suspended_till.to_date.iso8601 unless user.suspended_forever?),
        automated_detection:,
        automated_decision:,
      }.compact
    when :reject_and_silence
      user = target_created_by.reload

      {
        decision_facts:
          "The author of a post held for approval had their ability to participate restricted.",
        decision_provision: "DECISION_PROVISION_PARTIAL_SUSPENSION",
        content_type: ["CONTENT_TYPE_OTHER"],
        content_type_other: "User account",
        content_date: user.created_at.to_date.iso8601,
        end_date_service_restriction:
          (user.silenced_till.to_date.iso8601 unless user.silenced_forever?),
        automated_detection:,
        automated_decision:,
      }.compact
    when :delete_user, :delete_and_block_user, :delete_user_block
      user = result.deleted_user

      {
        decision_facts: "The author of a post held for approval had their account deleted.",
        decision_account: "DECISION_ACCOUNT_TERMINATED",
        content_type: ["CONTENT_TYPE_OTHER"],
        content_type_other: "User account",
        content_date: user.created_at.to_date.iso8601,
        automated_detection:,
        automated_decision:,
      }
    end
  end

  def delete_opts
    {
      context: I18n.t("reviewables.actions.delete_user.reason"),
      delete_posts: true,
      block_urls: true,
      delete_as_spammer: true,
    }
  end

  def compute_user_stats
    return unless status_changed_from_or_to_pending?
    target_created_by&.user_stat&.update_pending_posts
  end

  def status_changed_from_or_to_pending?
    saved_change_to_id?(from: nil) && pending? || saved_change_to_status?(from: "pending")
  end

  # Approving content may lift the auto-silence it triggered, but not a staff-imposed silence
  def auto_silenced_for_this_reviewable?
    UserHistory
      .where(action: UserHistory.actions[:silence_user], target_user_id: target_created_by_id)
      .order(id: :desc)
      .pick(:reviewable_id, :acting_user_id) == [id, Discourse::SYSTEM_USER_ID]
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
