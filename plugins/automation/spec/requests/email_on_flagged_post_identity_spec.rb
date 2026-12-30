# frozen_string_literal: true

describe "EmailOnFlaggedPost recipient identity across username changes" do
  fab!(:admin)
  fab!(:victim) { Fabricate(:user, username: "staff_alice", email: "alice@example.com") }
  fab!(:flagger) { Fabricate(:user, trust_level: TrustLevel[2]) }
  fab!(:topic)
  fab!(:post) { Fabricate(:post, topic: topic) }

  fab!(:automation) do
    Fabricate(
      :automation,
      script: DiscourseAutomation::Scripts::EMAIL_ON_FLAGGED_POST,
      trigger: DiscourseAutomation::Triggers::POST_FLAG_CREATED,
    )
  end

  def recipients_value
    automation.reload.fields.find_by(name: "recipients").resolved_metadata["value"]
  end

  def queued_flag_email_recipients
    Jobs::DiscourseAutomation::SendFlagEmail.jobs.map { |job| job["args"].first["email"] }
  end

  before do
    SiteSetting.discourse_automation_enabled = true
    SiteSetting.disable_emails = "no"

    automation.upsert_field!("recipients", "users", { value: [victim.username] })
    automation.upsert_field!(
      "email_template",
      "message",
      { value: I18n.t("discourse_automation.scriptables.email_on_flagged_post.default_template") },
    )

    sign_in(admin)
  end

  it "keeps flag emails on the renamed account while the rename job is still queued" do
    put "/u/#{victim.username}/preferences/username.json",
        params: {
          new_username: "staff_alice_renamed",
        }
    expect(response.status).to eq(200)
    expect(Jobs::UpdateUsername.jobs.size).to eq(1)

    attacker = Fabricate(:user, username: "staff_alice", email: "attacker@example.com")
    result = PostActionCreator.spam(flagger, post)
    expect(result.success).to eq(true)

    recipients = queued_flag_email_recipients
    expect(recipients).to include(victim.email)
    expect(recipients).not_to include(attacker.email)
  end

  it "drops a deleted recipient without delivering to a replacement reusing the username" do
    other_recipient = Fabricate(:user, username: "kept_recipient", email: "kept@example.com")
    literal_email = "alerts@example.com"
    automation.upsert_field!(
      "recipients",
      "users",
      { value: [victim.username, other_recipient.username, literal_email] },
    )

    delete "/u/#{victim.username}.json"
    expect(response.status).to eq(200)
    expect(recipients_value).to eq([other_recipient.username, literal_email])

    replacement = Fabricate(:user, username: "staff_alice", email: "replacement@example.com")
    result = PostActionCreator.spam(flagger, post)
    expect(result.success).to eq(true)

    recipients = queued_flag_email_recipients
    expect(recipients).to include(other_recipient.email, literal_email)
    expect(recipients).not_to include(replacement.email)
  end

  it "does not let a stale admin form rebind a renamed recipient to the reclaimed username" do
    stale_metadata = automation.reload.fields.find_by(name: "recipients").metadata.deep_dup

    put "/u/#{victim.username}/preferences/username.json",
        params: {
          new_username: "staff_alice_renamed",
        }
    expect(response.status).to eq(200)

    attacker = Fabricate(:user, username: "staff_alice", email: "attacker@example.com")

    put "/admin/plugins/automation/automations/#{automation.id}.json",
        params: {
          automation: {
            name: "Renamed automation",
            fields: [
              {
                name: "recipients",
                component: "users",
                target: "script",
                metadata: stale_metadata,
              },
            ],
          },
        },
        as: :json
    expect(response.status).to eq(200)
    expect(recipients_value).to eq(%w[staff_alice_renamed])

    result = PostActionCreator.spam(flagger, post)
    expect(result.success).to eq(true)

    recipients = queued_flag_email_recipients
    expect(recipients).to include(victim.email)
    expect(recipients).not_to include(attacker.email)
  end

  it "keeps migrated recipients unresolved without an explicit account selection" do
    recipients_field = automation.reload.fields.find_by(name: "recipients")
    recipients_field.update_columns(
      metadata: {
        "value" => [],
        "user_ids" => [],
        "unresolved" => [victim.username],
      },
    )

    put "/admin/plugins/automation/automations/#{automation.id}.json",
        params: {
          automation: {
            fields: [
              {
                name: "recipients",
                component: "users",
                target: "script",
                metadata: {
                  value: [victim.username],
                },
              },
            ],
          },
        },
        as: :json
    expect(response.status).to eq(200)
    expect(recipients_field.reload.resolved_metadata["unresolved"]).to eq([victim.username])
    expect(automation.reload.enabled).to eq(false)
  end
end
