# frozen_string_literal: true

describe "Assign | User Preferences" do
  with_select_controls(false)

  fab!(:user)

  let(:selector) { "[data-setting-name='user-notification-level-when-assigned'] .combobox" }

  before { sign_in(user) }

  describe "when discourse-assign is disabled" do
    before { SiteSetting.assign_enabled = false }

    it "does not show the 'when assigned' tracking user preference" do
      visit "/my/preferences/tracking"

      expect(page).not_to have_css(selector)
    end
  end

  describe "when discourse-assign is enabled" do
    before { SiteSetting.assign_enabled = true }

    let(:when_assigned) { PageObjects::Components::SelectKit.new(selector) }

    it "supports changing the 'when assigned' tracking user preference" do
      visit "/my/preferences/tracking"

      expect(when_assigned).to have_selected_value("watch_topic")

      when_assigned.expand
      when_assigned.select_row_by_value("track_topic")

      page.find("button.save-changes").click
      expect(page).to have_css(".save-button .saved")
      page.refresh

      expect(when_assigned).to have_selected_value("track_topic")
    end

    context "with the new select controls" do
      with_select_controls(true)

      let(:when_assigned) do
        PageObjects::Components::UiKit::DSelect.at(
          "[data-setting-name='user-notification-level-when-assigned'] .d-select",
        )
      end

      it "saves the 'when assigned' tracking user preference" do
        visit "/my/preferences/tracking"

        expect(when_assigned).to have_selected_value("watch_topic")

        when_assigned.select_value("track_topic")
        page.find("button.save-changes").click

        expect(page).to have_css(".save-button .saved")

        page.refresh

        expect(when_assigned).to have_selected_value("track_topic")
      end
    end
  end
end
