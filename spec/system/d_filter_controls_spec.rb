# frozen_string_literal: true

describe "DFilterControls" do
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

  describe "text filtering" do
    it "filters plugins by text input" do
      page.visit("/admin/plugins")

      expect(page).to have_css(".d-filter-controls")
      expect(page).to have_css(".admin-plugins-list__row", count: 2)

      filter_controls.type_in_search("csp")
      expect(page).to have_css(".admin-plugins-list__row", count: 1)

      filter_controls.clear_search
      expect(page).to have_css(".admin-plugins-list__row", count: 2)
    end
  end

  describe "dropdown filtering" do
    it "filters plugins by dropdown selection" do
      page.visit("/admin/plugins")

      expect(page).to have_css(".d-filter-controls")

      filter_controls.select_dropdown_option("Enabled")
      expect(page).to have_css(".admin-plugins-list__row", count: 2)

      filter_controls.select_dropdown_option("Disabled")
      expect(page).to have_css(".admin-plugins-list__row", count: 0)

      filter_controls.select_dropdown_option("All")
      expect(page).to have_css(".admin-plugins-list__row", count: 2)
    end
  end

  describe "reset functionality" do
    it "shows reset button when filters are active and no results" do
      page.visit("/admin/plugins")

      expect(page).to have_css(".d-filter-controls")

      expect(filter_controls).to have_no_no_results_reset_button
      filter_controls.type_in_search("xyznonexistent")
      expect(page).to have_css(".admin-plugins-list__row", count: 0)
      expect(filter_controls).to have_no_results_reset_button

      filter_controls.click_no_results_reset_button
      expect(filter_controls.component).to have_field(class: "d-filter-controls__input", with: "")
      expect(page).to have_css(".admin-plugins-list__row", count: 2)
    end

    it "also shows reset button when there are results and active filters" do
      page.visit("/admin/plugins")

      expect(page).to have_css(".d-filter-controls")

      expect(filter_controls).to have_no_reset_button
      filter_controls.type_in_search("csp")
      expect(page).to have_css(".admin-plugins-list__row", count: 1)
      expect(filter_controls).to have_reset_button

      filter_controls.click_reset_button
      expect(filter_controls.component).to have_field(class: "d-filter-controls__input", with: "")
      expect(page).to have_css(".admin-plugins-list__row", count: 2)
    end
  end

  describe "no results message" do
    it "shows configurable no results message" do
      page.visit("/admin/plugins")

      expect(page).to have_css(".d-filter-controls")

      filter_controls.type_in_search("xyznonexistent")
      expect(page).to have_css(".admin-plugins-list__row", count: 0)
      expect(filter_controls).to have_no_results_message
    end
  end
end
