# frozen_string_literal: true

describe "Assign | User Preferences" do
  with_select_controls(false)

  fab!(:user)

  let(:selector) { "[data-setting-name='user-notification-level-when-assigned'] .combobox" }

  let(:email_level_selector) { "[data-setting-name='user-email-level-when-assigned'] .combobox" }

  before { sign_in(user) }

  def save_changes
    page.find("button.save-changes").click
    expect(page).to have_css(".save-button .saved")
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

    context "with the new select controls" do
      with_select_controls(true)

      let(:when_assigned) do
        PageObjects::Components::UiKit::DSelect.at(
          "[data-setting-name='user-notification-level-when-assigned'] .d-select",
        )
      end

      it "saves the 'when assigned' tracking user preference" do
        visit "/my/preferences/tracking"

        expect(when_assigned).to have_value("watch_topic")

        when_assigned.select("track_topic")
        page.find("button.save-changes").click

        expect(page).to have_css(".save-button .saved")

        page.refresh

        expect(when_assigned).to have_value("track_topic")
      end
    end

    it "does not show the assignment emails preference to a user who can't be assigned" do
      visit "/my/preferences/emails"

      expect(page).to have_css("button.save-changes")
      expect(page).to have_no_css(email_level_selector)
    end

    context "when the user can be assigned" do
      fab!(:user, :moderator)

      let(:email_level) { PageObjects::Components::SelectKit.new(email_level_selector) }

      it "follows the site default for assignment emails until the user chooses a level" do
        SiteSetting.assign_mailer = AssignMailer.levels[:always]
        visit "/my/preferences/emails"

        expect(email_level).to have_selected_value("always")

        save_changes
        SiteSetting.assign_mailer = AssignMailer.levels[:different_users]
        page.refresh

        expect(email_level).to have_selected_value("different_users")

        email_level.expand
        email_level.select_row_by_value("never")
        save_changes
        page.refresh

        expect(email_level).to have_selected_value("never")
      end

      context "with the new select controls" do
        with_select_controls(true)

        let(:email_level) do
          PageObjects::Components::UiKit::DSelect.at(
            "[data-setting-name='user-email-level-when-assigned'] .d-select",
          )
        end

        it "follows the site default for assignment emails until the user chooses a level" do
          SiteSetting.assign_mailer = AssignMailer.levels[:always]
          visit "/my/preferences/emails"

          expect(email_level).to have_value("always")

          save_changes
          SiteSetting.assign_mailer = AssignMailer.levels[:different_users]
          page.refresh

          expect(email_level).to have_value("different_users")

          email_level.select("never")
          save_changes
          page.refresh

          expect(email_level).to have_value("never")
        end
      end
    end
  end
end
