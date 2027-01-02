# frozen_string_literal: true

RSpec.describe "Live admin navigation" do
  fab!(:admin)

  before do
    SiteSetting.live_enabled = true
    sign_in(admin)
  end

  it "highlights only the current feature tab" do
    visit("/admin/plugins/live/settings")

    tabs = ".admin-feature-item__tab"
    tab_name = ->(id) { I18n.t("admin_js.admin.new_navigation.registry.tabs.live.#{id}.name") }
    expect(page).to have_css(tabs, count: 6)
    expect(page).to have_css("#{tabs}.active", count: 1)
    expect(page).to have_css("#{tabs}.active", text: tab_name["settings"])

    names = %w[overview live_rooms recordings reports settings].map { |id| tab_name[id] }
    names << I18n.t("admin_js.admin.new_navigation.tab.advanced_name")

    names.each do |name|
      find("#{tabs} a", text: name, exact_text: true).click

      expect(page).to have_css("#{tabs}.active", count: 1)
      expect(page).to have_css("#{tabs}.active", text: name)
    end
  end
end
