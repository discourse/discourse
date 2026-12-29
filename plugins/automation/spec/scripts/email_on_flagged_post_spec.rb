# frozen_string_literal: true

describe "EmailOnFlaggedPost" do
  fab!(:recipient) { Fabricate(:user, email: "recipient@example.com") }
  fab!(:user_2, :user)
  fab!(:flagger) { Fabricate(:user, trust_level: TrustLevel[2]) }
  fab!(:second_flagger) { Fabricate(:user, trust_level: TrustLevel[2]) }
  fab!(:topic)
  fab!(:post) { Fabricate(:post, topic: topic) }

  fab!(:automation) do
    Fabricate(
      :automation,
      script: DiscourseAutomation::Scripts::EMAIL_ON_FLAGGED_POST,
      trigger: DiscourseAutomation::Triggers::POST_FLAG_CREATED,
    )
  end

  before do
    SiteSetting.discourse_automation_enabled = true
    SiteSetting.disable_emails = "no"
  end

  it "rejects email addresses that are invalid" do
    automation.upsert_field!("recipients", "users", { value: ["@invalid-email"] })

    expect do
      result = PostActionCreator.spam(flagger, post)
      expect(result.success).to eq(true)
    end.not_to change { Jobs::DiscourseAutomation::SendFlagEmail.jobs.length }
  end

  it "rejects usernames that do not exist" do
    automation.upsert_field!("recipients", "users", { value: ["nonexistent_user"] })

    expect do
      result = PostActionCreator.spam(flagger, post)
      expect(result.success).to eq(true)
    end.not_to change { Jobs::DiscourseAutomation::SendFlagEmail.jobs.length }
  end

  it "matches configured usernames exactly, ignoring other usernames that contain them" do
    configured = Fabricate(:user, username: "flag_target", email: "target@example.com")
    Fabricate(:user, username: "flag_target_extra", email: "extra@example.com")
    Fabricate(:user, username: "flag_targets", email: "targets@example.com")

    automation.upsert_field!(
      "recipients",
      "users",
      { value: ["Flag_Target", "MISSING_TARGET", recipient.email, recipient.email] },
    )

    result = PostActionCreator.spam(flagger, post)
    expect(result.success).to eq(true)

    emails = Jobs::DiscourseAutomation::SendFlagEmail.jobs.map { |job| job["args"].first["email"] }
    expect(emails).to contain_exactly(configured.email, recipient.email)
  end

  it "deduplicates email addresses" do
    automation.upsert_field!("recipients", "users", { value: [recipient.email, recipient.email] })

    expect do
      result = PostActionCreator.spam(flagger, post)
      expect(result.success).to eq(true)
    end.to change { Jobs::DiscourseAutomation::SendFlagEmail.jobs.length }.by(1)
  end

  it "enqueues emails for more than 50 username recipients and email-address recipients" do
    users =
      Array.new(51) do |index|
        Fabricate(:user, username: "flag_recipient_#{index.to_s.rjust(2, "0")}")
      end
    automation.upsert_field!(
      "recipients",
      "users",
      { value: users.map(&:username) + [recipient.email, users.first.email] },
    )

    result = PostActionCreator.spam(flagger, post)

    expect(result.success).to eq(true)
    emails = Jobs::DiscourseAutomation::SendFlagEmail.jobs.map { |job| job["args"].first["email"] }
    expect(emails).to contain_exactly(recipient.email, *users.map(&:email))
  end

  it "enqueues a job per recipient with placeholders applied" do
    automation.upsert_field!("recipients", "users", { value: [recipient.email, user_2.username] })

    field =
      automation.upsert_field!(
        "email_template",
        "message",
        {
          value: I18n.t("discourse_automation.scriptables.email_on_flagged_post.default_template"),
        },
      )

    result = nil

    expect do
      result = PostActionCreator.spam(flagger, post)
      expect(result.success).to eq(true)
    end.to change { Jobs::DiscourseAutomation::SendFlagEmail.jobs.length }.by(2)

    expect_job_enqueued(
      job: Jobs::DiscourseAutomation::SendFlagEmail,
      args: {
        email: recipient.email,
        email_template_automation_field_id: field.id,
        post_action_id: result.post_action.id,
      },
    )

    expect_job_enqueued(
      job: Jobs::DiscourseAutomation::SendFlagEmail,
      args: {
        email: user_2.primary_email.email,
        email_template_automation_field_id: field.id,
        post_action_id: result.post_action.id,
      },
    )
  end
end
