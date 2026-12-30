# frozen_string_literal: true

DiscourseAutomation::Scriptable.add(DiscourseAutomation::Scripts::SUSPEND_USER_BY_EMAIL) do
  version 1

  triggerables %i[api_call]

  field :reason, component: :text, required: true
  field :suspend_until, component: :date_time, required: true
  field :actor, component: :user

  script do |context, fields|
    email = context["email"]
    next unless target = UserEmail.find_by(email: email)&.user

    next if target.suspended?

    actor = utils.resolve_actor(fields["actor"])
    next unless actor
    guardian = Guardian.new(actor)
    guardian.ensure_can_suspend!(target)

    suspend_until = context["suspend_until"].presence || fields.dig("suspend_until", "value")
    reason = context["reason"].presence || fields.dig("reason", "value")

    UserSuspender.new(target, suspended_till: suspend_until, reason:, by_user: actor).suspend
  end
end
