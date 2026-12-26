# frozen_string_literal: true

describe "Admin logs and screening" do
  fab!(:admin)

  before { sign_in(admin) }

  # parity: logs.screened-ips.happy-path
  it "lets an admin block an IP address and allow it again" do
    visit("/admin/features/logs-and-screening/screened-ips")

    find(".screened-ip-add").click
    form = PageObjects::Components::FormKit.new(".screened-ip-address-modal .form-kit")
    form.field("ip_address").fill_in("203.0.113.7")
    form.submit

    row = find(".screened-ip-addresses .admin-list-item", text: "203.0.113.7")
    expect(row).to have_css(
      ".action",
      text: I18n.t("admin_js.admin.logs.screened_ips.actions.block"),
    )

    row.click_button(I18n.t("admin_js.admin.logs.screened_ips.actions.do_nothing"))

    expect(row).to have_button(I18n.t("admin_js.admin.logs.screened_ips.actions.block"))
    try_until_success do
      expect(ScreenedIpAddress.find_by(ip_address: "203.0.113.7").action_type).to eq(
        ScreenedIpAddress.actions[:do_nothing],
      )
    end
  end
end
