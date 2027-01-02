# frozen_string_literal: true

RSpec.describe "Use member checklist" do
  fab!(:user)
  let(:checklist) { PageObjects::Pages::MemberOnboardingChecklist.new }

  before do
    SiteSetting.enable_member_onboarding = true
    sign_in(user)
  end

  it "lets members resume, minimize, undo items, and finish with a celebration that closes itself" do
    checklist.open
    expect(checklist).to have_progress("0 of 3 complete")
    try_until_success { expect(MemberOnboarding::Reporting.summary["seen"]).to eq(1) }
    expect(checklist).to have_profile_link
    checklist.toggle("Complete your profile")
    expect(checklist).to have_progress("1 of 3 complete")
    page.refresh
    expect(checklist).to have_completed_item("Complete your profile")
    expect(MemberOnboarding::Reporting.summary["seen"]).to eq(1)
    checklist.minimize
    expect(checklist).to have_minimized_checklist
    page.refresh
    expect(checklist).to have_minimized_checklist
    checklist.expand
    checklist.toggle("Add a profile picture")
    expect(checklist).to have_progress("2 of 3 complete")
    checklist.toggle("Complete your profile")
    expect(checklist).to have_progress("1 of 3 complete")
    checklist.toggle("Complete your profile")
    expect(checklist).to have_progress("2 of 3 complete")
    expect(checklist).to have_profile_link
    checklist.pause_dismissal_fade
    checklist.complete_with_paused_countdown("Read community guidelines")
    expect(checklist).to have_progress("3 of 3 complete")
    expect(checklist).to have_completion_summary
    expect(checklist).to have_confetti
    checklist.finish_countdown
    expect(checklist).to have_fading_checklist
    checklist.finish_dismissal_fade
    expect(checklist).to have_no_checklist
    page.refresh
    expect(checklist).to have_no_checklist
    expect(MemberOnboarding::Reporting.summary).to include(
      "seen" => 1,
      "engaged" => 1,
      "completed" => 1,
      "dismissed" => 1,
      "dismissed_without_completion" => 0,
    )
  end

  it "lets members close the celebration early and keeps it dismissed after reload" do
    checklist.open
    checklist.toggle("Complete your profile")
    expect(checklist).to have_progress("1 of 3 complete")
    checklist.toggle("Add a profile picture")
    expect(checklist).to have_progress("2 of 3 complete")
    checklist.pause_dismissal_fade
    checklist.complete_with_paused_countdown("Read community guidelines")
    expect(checklist).to have_completion_summary
    checklist.close_completion
    expect(checklist).to have_fading_checklist
    checklist.finish_dismissal_fade
    expect(checklist).to have_no_checklist
    page.refresh
    expect(checklist).to have_no_checklist
  end

  it "keeps completion dismissed when reloading during the celebration" do
    checklist.open
    checklist.toggle("Complete your profile")
    expect(checklist).to have_progress("1 of 3 complete")
    checklist.toggle("Add a profile picture")
    expect(checklist).to have_progress("2 of 3 complete")
    checklist.complete_with_paused_countdown("Read community guidelines")
    expect(checklist).to have_completion_summary
    page.refresh
    expect(checklist).to have_no_checklist
  end

  it "lets members finish with a quiet summary when they prefer reduced motion" do
    page.driver.with_browser_page do |browser_page|
      session = browser_page.context.new_cdp_session(browser_page)
      session.send_message(
        "Emulation.setEmulatedMedia",
        params: {
          features: [{ name: "prefers-reduced-motion", value: "reduce" }],
        },
      )
      checklist.open
      checklist.toggle("Complete your profile")
      expect(checklist).to have_progress("1 of 3 complete")
      checklist.toggle("Add a profile picture")
      expect(checklist).to have_progress("2 of 3 complete")
      checklist.complete_with_paused_countdown("Read community guidelines")
      expect(checklist).to have_completion_summary
      expect(checklist).to have_no_confetti
      expect(checklist).to have_stepped_countdown
      checklist.finish_countdown
      expect(checklist).to have_no_checklist
      page.refresh
      expect(checklist).to have_no_checklist
    ensure
      begin
        session&.send_message("Emulation.setEmulatedMedia", params: { features: [] })
      ensure
        session&.detach
      end
    end
  end

  it "lets members dismiss a partially completed checklist" do
    checklist.open
    checklist.toggle("Complete your profile")
    expect(checklist).to have_progress("1 of 3 complete")
    checklist.dismiss
    expect(checklist).to have_no_checklist
    page.refresh
    expect(checklist).to have_no_checklist
  end

  it "lets members use the keyboard and labelled icon controls" do
    checklist.open
    expect(checklist).to have_icon_controls
    checklist.toggle_with_keyboard("Complete your profile")
    expect(checklist).to have_completed_item("Complete your profile")
    checklist.minimize
    expect(checklist).to have_minimized_checklist
    checklist.expand
    expect(checklist).to have_completed_item("Complete your profile")
  end

  it "lets mobile members dismiss an untouched checklist" do
    page.current_window.resize_to(390, 844)
    checklist.open
    checklist.dismiss
    expect(checklist).to have_no_checklist
    page.refresh
    expect(checklist).to have_no_checklist
    expect(MemberOnboarding::Reporting.summary).to include(
      "seen" => 1,
      "engaged" => 0,
      "dismissed_without_completion" => 1,
    )
  ensure
    page.current_window.resize_to(1400, 1000)
  end
end
