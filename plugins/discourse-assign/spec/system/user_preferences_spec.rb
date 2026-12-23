# frozen_string_literal: true

describe "Assign | User Preferences" do
  fab!(:user)

  let(:selector) { "[data-setting-name='user-notification-level-when-assigned'] .combobox" }

  before { sign_in(user) }

  def save_changes
    page.find("button.save-changes").click
    expect(page).to have_css(".saved")
  end

  describe "when discourse-assign is disabled" do
    before { SiteSetting.assign_enabled = false }

    it "does not show the 'when assigned' tracking user preference" do
      visit "/my/preferences/tracking"

      expect(page).not_to have_css(selector)
    end
  end

  describe "when discourse-assign is enabled" do
    before { SiteSetting.assign_enabled = true }

    let(:email_level) { I18n.t("js.user.email_level_when_assigned.label") }
    let(:when_assigned) { PageObjects::Components::SelectKit.new(selector) }

    it "supports changing the 'when assigned' tracking user preference" do
      visit "/my/preferences/tracking"

      expect(when_assigned).to have_selected_value("watch_topic")

      when_assigned.expand
      when_assigned.select_row_by_value("track_topic")

      save_changes
      page.refresh

      expect(when_assigned).to have_selected_value("track_topic")
    end

    it "does not show the assignment emails preference to a user who can't be assigned" do
      visit "/my/preferences/emails"

      expect(page).to have_css("button.save-changes")
      expect(page).to have_no_select(email_level)
    end

    context "when the user can be assigned" do
      fab!(:user, :moderator)

      it "follows the site default for assignment emails until the user chooses a level" do
        SiteSetting.assign_mailer = AssignMailer.levels[:always]
        visit "/my/preferences/emails"

        expect(page).to have_select(email_level, selected: "Always")

        save_changes
        SiteSetting.assign_mailer = AssignMailer.levels[:different_users]
        page.refresh

        expect(page).to have_select(email_level, selected: "Only by someone else")

        page.select("Always", from: email_level)
        save_changes
        page.refresh

        expect(page).to have_select(email_level, selected: "Always")

        click_button(I18n.t("js.user.email_preferences.unsubscribe_from_all"))
        save_changes
        page.refresh

        expect(page).to have_select(email_level, selected: "Never")
      end
    end
  end
end
