# frozen_string_literal: true

RSpec.describe "Admin reports settings" do
  fab!(:admin)

  before { sign_in(admin) }

  # parity: reports.settings.setting-set
  it "lists only the site traffic explorer's event limit, a dashboard setting" do
    get "/admin/config/site_settings.json", params: { filter_area: "reports" }

    expect(response.status).to eq(200)
    expect(response.parsed_body["site_settings"]).to contain_exactly(
      include(
        "setting" => "site_traffic_explorer_event_limit",
        "category" => "dashboard",
        "admin_level" => "advanced",
      ),
    )

    get "/admin/features/analytics/reports/settings"
    expect(response).to redirect_to("/admin/all-settings?filter=site_traffic_explorer_event_limit")
  end
end
