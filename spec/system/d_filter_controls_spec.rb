# frozen_string_literal: true

describe "DFilterControls" do
  with_select_controls(false)

  fab!(:admin)

  let(:filter_controls) { PageObjects::Components::DFilterControls.new(".d-filter-controls") }

  before do
    sign_in(admin)

    csp_extension =
      Plugin::Instance.parse_from_source(
        Rails.root.join("spec/fixtures/plugins/csp_extension/plugin.rb").to_s,
      )
    my_plugin =
      Plugin::Instance.parse_from_source(
        Rails.root.join("spec/fixtures/plugins/my_plugin/plugin.rb").to_s,
      )

    Discourse.stubs(:plugins_sorted_by_name).returns([csp_extension, my_plugin])
  end

  it "lets admins search plugins and reset matching or empty results" do
    page.visit("/admin/plugins")

    expect(page).to have_css(".admin-plugins-list__row", count: 2)
    expect(filter_controls).to have_disabled_reset_button
    expect(filter_controls).to have_no_no_results_reset_button

    filter_controls.type_in_search("csp")
    expect(page).to have_css(".admin-plugins-list__row", count: 1)

    filter_controls.clear_search
    expect(page).to have_css(".admin-plugins-list__row", count: 2)
    expect(filter_controls).to have_disabled_reset_button

    filter_controls.type_in_search("csp")
    expect(page).to have_css(".admin-plugins-list__row", count: 1)

    filter_controls.click_reset_button
    expect(filter_controls.component).to have_field(class: "d-filter-controls__input", with: "")
    expect(page).to have_css(".admin-plugins-list__row", count: 2)

    filter_controls.type_in_search("xyznonexistent")
    expect(page).to have_css(".admin-plugins-list__row", count: 0)
    expect(filter_controls).to have_no_results_message
    expect(filter_controls).to have_no_results_reset_button

    filter_controls.click_no_results_reset_button
    expect(filter_controls.component).to have_field(class: "d-filter-controls__input", with: "")
    expect(page).to have_css(".admin-plugins-list__row", count: 2)
    expect(filter_controls).to have_disabled_reset_button
  end

  it "lets admins filter plugins by status" do
    page.visit("/admin/plugins")

    filter_controls.select_dropdown_option("Enabled")
    expect(page).to have_css(".admin-plugins-list__row", count: 2)

    filter_controls.select_dropdown_option("Disabled")
    expect(page).to have_css(".admin-plugins-list__row", count: 0)

    filter_controls.select_dropdown_option("All")
    expect(page).to have_css(".admin-plugins-list__row", count: 2)
  end

  context "with the new select controls" do
    with_select_controls(true)

    it "lets admins filter plugins by status" do
      page.visit("/admin/plugins")

      filter_controls.select_dropdown_option("Enabled")
      expect(page).to have_css(".admin-plugins-list__row", count: 2)

      filter_controls.select_dropdown_option("Disabled")
      expect(page).to have_css(".admin-plugins-list__row", count: 0)

      filter_controls.select_dropdown_option("All")
      expect(page).to have_css(".admin-plugins-list__row", count: 2)
    end
  end
end
