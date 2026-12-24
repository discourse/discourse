# frozen_string_literal: true

describe "Automation bindings after the configured account is deleted" do
  fab!(:admin)
  fab!(:sender) { Fabricate(:moderator, username: "configured_sender") }
  fab!(:group)
  fab!(:automation) do
    Fabricate(
      :automation,
      script: DiscourseAutomation::Scripts::SEND_PMS,
      trigger: DiscourseAutomation::Triggers::USER_ADDED_TO_GROUP,
      enabled: true,
    )
  end

  let(:pm_title) { "Automation private message" }

  def sender_field
    automation.reload.fields.find_by(name: "sender", target: "script")
  end

  def sender_metadata
    sender_field.resolved_metadata
  end

  def sent_pm_topics
    Topic.where(archetype: Archetype.private_message, title: pm_title)
  end

  def enable_only!
    put "/admin/plugins/automation/automations/#{automation.id}.json",
        params: {
          automation: {
            enabled: true,
          },
        }
  end

  before do
    SiteSetting.discourse_automation_enabled = true
    SiteSetting.unique_posts_mins = 0

    automation.upsert_field!("joined_group", "group", { value: group.id }, target: "trigger")
    automation.upsert_field!("sender", "user", { value: sender.username })
    automation.upsert_field!(
      "sendable_pms",
      "pms",
      { value: [{ title: pm_title, raw: "Hello {{receiver_username}}, this is automated." }] },
    )

    sign_in(admin)
  end

  it "does not let a replacement account inherit a deleted sender, but allows explicit repair" do
    stale_metadata = sender_field.metadata.deep_dup

    delete "/u/#{sender.username}.json"
    expect(response.status).to eq(200)
    expect(sender_metadata).to eq("unresolved" => sender.username)

    replacement =
      Fabricate(:moderator, username: "configured_sender", email: "replacement@example.com")

    put "/admin/plugins/automation/automations/#{automation.id}.json",
        params: {
          automation: {
            name: "Renamed automation",
            enabled: true,
            fields: [
              { name: "sender", component: "user", target: "script", metadata: stale_metadata },
            ],
          },
        },
        as: :json
    expect(response.status).to eq(422)
    expect(sender_metadata).to eq("unresolved" => sender.username)

    enable_only!
    expect(response.status).to eq(422)
    expect { group.add(Fabricate(:user)) }.not_to change { sent_pm_topics.count }
    expect(sent_pm_topics.where(user_id: replacement.id)).to be_empty

    repaired_sender = Fabricate(:moderator, username: "repaired_sender")
    put "/admin/plugins/automation/automations/#{automation.id}.json",
        params: {
          automation: {
            fields: [
              {
                name: "sender",
                component: "user",
                target: "script",
                metadata: {
                  value: repaired_sender.username,
                  selected_user_ids: [repaired_sender.id],
                },
              },
            ],
          },
        },
        as: :json
    expect(response.status).to eq(200)
    expect(sender_metadata).to include(
      "value" => repaired_sender.username,
      "user_ids" => [repaired_sender.id],
    )

    expect { group.add(Fabricate(:user)) }.to change { sent_pm_topics.count }.by(1)
    expect(sent_pm_topics.last.first_post.user_id).to eq(repaired_sender.id)
  end
end
