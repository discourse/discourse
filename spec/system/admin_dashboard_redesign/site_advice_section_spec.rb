# frozen_string_literal: true

describe "Admin Dashboard Redesign | Site Advice section" do
  let(:dashboard) { PageObjects::Pages::AdminDashboard.new }

  context "when signed in as an admin" do
    fab!(:current_user, :admin)

    before { sign_in(current_user) }

    it "shows every active problem with its count, severity order, and actions" do
      dashboard.visit

      expect(dashboard).to have_no_site_advice

      host_names = Fabricate(:admin_notice, identifier: "host_names", priority: "low")
      starttls = Fabricate(:admin_notice, identifier: "starttls_disabled", priority: "high")

      dashboard.visit

      expect(dashboard).to have_site_advice_at_top
      expect(dashboard).to have_site_advice_title(
        I18n.t("admin_js.admin.dashboard.site_advice.title", count: 2),
      )
      expect(dashboard).to have_first_site_advice_problem(starttls)
      expect(dashboard).to have_site_advice_problem(host_names)
      expect(dashboard).to have_ignore_button_for(starttls)
      expect(dashboard).to have_ignore_button_for(host_names)
      expect(dashboard).to have_site_advice_refresh_button
    end

    it "lets an admin ignore a problem and refresh the list in place" do
      ProblemCheck.stubs(:realtime).returns(stub(run_all: nil))

      host_names = Fabricate(:admin_notice, identifier: "host_names", priority: "low")
      resolved = Fabricate(:admin_notice, identifier: "starttls_disabled", priority: "high")

      dashboard.visit
      dashboard.ignore_site_advice_problem(host_names)

      expect(dashboard).to have_no_site_advice_problem(host_names)

      resolved.destroy!
      subfolder = Fabricate(:admin_notice, identifier: "subfolder_ends_in_slash", priority: "low")

      dashboard.refresh_site_advice

      expect(dashboard).to have_no_site_advice_problem(host_names)
      expect(dashboard).to have_no_site_advice_problem(resolved)
      expect(dashboard).to have_site_advice_problem(subfolder)
    end
  end

  context "when signed in as a moderator" do
    fab!(:moderator)

    before { sign_in(moderator) }

    it "shows the advice read-only, without any Ignore buttons" do
      host_names = Fabricate(:admin_notice, identifier: "host_names", priority: "low")

      dashboard.visit

      expect(dashboard).to have_site_advice
      expect(dashboard).to have_site_advice_problem(host_names)
      expect(dashboard).to have_no_ignore_buttons
      expect(dashboard).to have_site_advice_refresh_button
    end
  end
end
