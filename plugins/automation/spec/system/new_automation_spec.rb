# frozen_string_literal: true

describe "DiscourseAutomation | New automation" do
  fab!(:admin)

  before do
    SiteSetting.discourse_automation_enabled = true
    sign_in(admin)
  end

  let(:new_automation_page) { PageObjects::Pages::NewAutomation.new }

  context "when a script is clicked" do
    # parity: plugin-automation.new-automation.navigates-automation-edit-route
    it "navigates to automation edit route" do
      new_automation_page.visit

      find(
        ".admin-section-landing-item__content",
        text: I18n.t("discourse_automation.scriptables.post.title"),
      ).click
      new_automation_page.select_trigger("recurring")

      expect(page).to have_css(".scriptables")
      expect(page).to have_css(".d-editor")
    end
  end
end
