# frozen_string_literal: true

RSpec.describe DiscourseAi::Agents::AdminAssistantAccess do
  fab!(:admin)

  it "is permissive by default and threads user and phase through restrictive modifiers" do
    expect(described_class.check(feature: :reports, user: admin, phase: :generation).allowed).to eq(
      true,
    )

    plugin = Plugin::Instance.new
    modifier =
      lambda do |decision, request|
        expect([request.feature, request.user, request.phase]).to eq([:reports, admin, :approval])
        decision.deny!("Unavailable")
      end
    DiscoursePluginRegistry.register_modifier(plugin, :admin_assistant_feature_access, &modifier)

    result = described_class.check(feature: :reports, user: admin, phase: :approval)
    expect(result).to have_attributes(allowed: false, message: "Unavailable")
  ensure
    if plugin && modifier
      DiscoursePluginRegistry.unregister_modifier(
        plugin,
        :admin_assistant_feature_access,
        &modifier
      )
    end
  end

  describe ".settings_off_text" do
    it "names the settings that are off and points upcoming changes to their own page" do
      SiteSetting.discourse_ai_enabled = true
      SiteSetting.ai_bot_enabled = false
      SiteSetting.ai_helper_enabled = false
      SiteSetting.stubs(:upcoming_change_metadata).returns({ ai_helper_enabled: {} })

      text =
        described_class.settings_off_text(%i[discourse_ai_enabled ai_bot_enabled ai_helper_enabled])

      expect(text).to include("site settings are turned off: `ai_bot_enabled`.")
      expect(text).to include("upcoming changes are turned off: `ai_helper_enabled`.")
      expect(text).not_to include("discourse_ai_enabled")
    end

    it "is blank when every setting is on" do
      SiteSetting.discourse_ai_enabled = true

      expect(described_class.settings_off_text(%i[discourse_ai_enabled])).to eq("")
    end
  end
end
