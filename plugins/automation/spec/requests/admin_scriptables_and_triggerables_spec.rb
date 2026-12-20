# frozen_string_literal: true

describe "Automation editor catalogue" do
  fab!(:admin)
  fab!(:moderator)

  before { SiteSetting.discourse_automation_enabled = true }

  describe "GET /admin/plugins/automation/scriptables" do
    # parity: plugin-automation.editor.scriptables
    it "lists every script with its translated name, sorted by name" do
      sign_in(admin)

      get "/admin/plugins/automation/scriptables.json"

      expect(response.status).to eq(200)
      scriptables = response.parsed_body["scriptables"]
      expect(scriptables.pluck("id")).to include("post", "send_pms")
      expect(scriptables.find { |s| s["id"] == "post" }["name"]).to eq(
        I18n.t("discourse_automation.scriptables.post.title"),
      )
      expect(scriptables.pluck("name")).to eq(scriptables.pluck("name").sort)
    end
  end

  describe "GET /admin/plugins/automation/triggerables" do
    # parity: plugin-automation.editor.triggerables
    it "lists every trigger, or only those the automation's script supports" do
      sign_in(admin)

      get "/admin/plugins/automation/triggerables.json"

      expect(response.status).to eq(200)
      all_ids = response.parsed_body["triggerables"].pluck("id")
      expect(all_ids).to include(DiscourseAutomation::Triggers::RECURRING)

      automation =
        Fabricate(:automation, script: "post", trigger: DiscourseAutomation::Triggers::RECURRING)
      supported = automation.scriptable.triggerables.map(&:to_s)

      get "/admin/plugins/automation/triggerables.json", params: { automation_id: automation.id }

      expect(response.parsed_body["triggerables"].pluck("id")).to match_array(supported)
      expect(supported.size).to be < all_ids.size
    end
  end

  # parity: plugin-automation.editor.access
  it "returns 404 for a moderator" do
    sign_in(moderator)

    get "/admin/plugins/automation/scriptables.json"
    expect(response.status).to eq(404)
    get "/admin/plugins/automation/triggerables.json"
    expect(response.status).to eq(404)
  end
end
