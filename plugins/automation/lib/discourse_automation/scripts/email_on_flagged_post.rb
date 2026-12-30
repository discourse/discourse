# frozen_string_literal: true

DiscourseAutomation::Scriptable.add(DiscourseAutomation::Scripts::EMAIL_ON_FLAGGED_POST) do
  version 1
  run_in_background if !Rails.env.test?

  triggerables [DiscourseAutomation::Triggers::POST_FLAG_CREATED]

  field :email_template,
        component: :message,
        required: true,
        accepts_placeholders: true,
        default_value:
          I18n.t("discourse_automation.scriptables.email_on_flagged_post.default_template")

  field :recipients, component: :users, required: true

  script do |context, fields, automation|
    recipients_field = fields["recipients"] || {}
    values = Array(recipients_field["value"])
    user_ids = recipients_field["user_ids"]
    user_ids = nil unless user_ids.is_a?(Array) && user_ids.length == values.length

    to_emails = []
    bound_user_ids = []

    values.each_with_index do |entry, index|
      id = user_ids ? user_ids[index].to_i : 0

      if id != 0
        bound_user_ids << id
      elsif Email.is_valid?(entry.to_s)
        to_emails << entry
      end
    end

    bound_user_ids
      .uniq
      .each_slice(User::MAX_FILTER_TERMS) do |ids|
        to_emails.concat(User.includes(:primary_email).where(id: ids).map(&:email))
      end

    to_emails.uniq!
    next if to_emails.blank?

    automation_email_template_field_id = automation.fields.where(name: "email_template").pick(:id)

    to_emails.each do |email|
      Jobs.enqueue(
        Jobs::DiscourseAutomation::SendFlagEmail,
        email:,
        email_template_automation_field_id: automation_email_template_field_id,
        post_action_id: context["post_action_id"],
      )
    end
  end
end
