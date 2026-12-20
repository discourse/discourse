# frozen_string_literal: true

RSpec.describe "Cakeday admin settings" do
  fab!(:admin)

  before do
    enable_current_plugin
    sign_in(admin)
  end

  # parity: plugin-cakeday.settings.setting-set
  it "lists the cake day and birthday switches and emojis" do
    get "/admin/config/site_settings.json", params: { plugin: "discourse-cakeday" }

    expect(response.status).to eq(200)
    expect(response.parsed_body["site_settings"].map { it["setting"] }).to contain_exactly(
      "cakeday_enabled",
      "cakeday_emoji",
      "cakeday_birthday_enabled",
      "cakeday_birthday_emoji",
    )
    expect(response.parsed_body["site_settings"].map { it["admin_tab"] }.uniq).to eq(
      ["anniversaries/cake-day"],
    )

    get "/admin/plugins/discourse-cakeday/settings"
    expect(response).to redirect_to("/admin/features/community/anniversaries/cake-day")
  end
end
