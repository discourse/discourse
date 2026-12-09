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
    expect(checklist).to be_above_welcome_banner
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
    checklist.complete_with_paused_clock("Read community guidelines")
    expect(checklist).to have_progress("3 of 3 complete")
    expect(checklist).to have_completion_summary
    expect(checklist).to have_confetti
    expect(checklist).to have_aligned_celebration
    expect(checklist).to have_countdown_fraction(1)
    checklist.advance_countdown_animation(1500)
    expect(checklist).to have_countdown_fraction(0.5)
    page.current_window.resize_to(390, 844)
    expect(checklist).to have_countdown_fraction(0.5)
    expect(checklist).to have_responsive_layout
    checklist.use_rtl_layout
    expect(checklist).to have_countdown_fraction(0.5)
    expect(checklist).to have_countdown_origin_on_right
    checklist.advance_completion_clock(2000)
    expect(checklist).to have_completion_summary
    checklist.advance_countdown_animation(3000)
    expect(checklist).to have_countdown_fraction(0)
    checklist.advance_completion_clock(1000)
    expect(checklist).to have_fading_checklist
    checklist.advance_completion_clock(300)
    checklist.resume_completion_clock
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
  ensure
    page.current_window.resize_to(1400, 1000)
  end

  it "lets members close the celebration early and keeps it dismissed after reload" do
    checklist.open
    checklist.toggle("Complete your profile")
    expect(checklist).to have_progress("1 of 3 complete")
    checklist.toggle("Add a profile picture")
    expect(checklist).to have_progress("2 of 3 complete")
    checklist.complete_with_paused_clock("Read community guidelines")
    expect(checklist).to have_completion_summary
    checklist.dismiss_completion_with_paused_clock
    expect(checklist).to have_fading_checklist
    checklist.advance_completion_clock(300)
    checklist.resume_completion_clock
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
    checklist.complete_with_paused_clock("Read community guidelines")
    expect(checklist).to have_completion_summary
    checklist.resume_completion_clock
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
      checklist.complete_with_paused_clock("Read community guidelines")
      expect(checklist).to have_completion_summary
      expect(checklist).to have_no_confetti
      expect(checklist).to have_stepped_countdown
      checklist.advance_completion_clock(3000)
      checklist.resume_completion_clock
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

  it "lets members use compact rows and labelled icon controls on wide and narrow screens" do
    page.current_window.resize_to(1400, 1000)
    checklist.open
    expect(checklist).to have_icon_controls
    expect(checklist).to have_compact_rows(stacked: false)
    checklist.toggle_with_keyboard("Complete your profile")
    expect(checklist).to have_completed_item("Complete your profile")
    expect(checklist).to have_profile_link
    page.current_window.resize_to(390, 844)
    expect(checklist).to have_compact_rows(stacked: true)
    expect(checklist).to have_responsive_layout
    checklist.minimize
    expect(checklist).to have_minimized_checklist
    checklist.expand
    expect(checklist).to have_completed_item("Complete your profile")
  ensure
    page.current_window.resize_to(1400, 1000)
  end

  it "keeps the checklist in the reading area with a short progress bar" do
    sidebar = PageObjects::Components::NavigationMenu::Sidebar.new
    page.current_window.resize_to(1400, 1000)
    checklist.open
    expect(sidebar).to be_visible
    expect(checklist).to be_within_reading_area
    expect(checklist).to have_compact_progress_bar
    sidebar.click_header_toggle
    expect(sidebar).to be_not_visible
    expect(checklist).to be_within_reading_area
    expect(checklist).to have_compact_progress_bar
    sidebar.click_header_toggle
    expect(sidebar).to be_visible
    expect(checklist).to be_within_reading_area
    checklist.minimize
    expect(checklist).to be_within_reading_area
    expect(checklist).to have_compact_progress_bar
    checklist.expand
    page.current_window.resize_to(390, 844)
    expect(checklist).to be_within_reading_area
    expect(checklist).to have_compact_progress_bar
    expect(checklist).to have_responsive_layout
  ensure
    page.current_window.resize_to(1400, 1000)
  end

  it "keeps action link colors consistent with their visited styling through completion changes" do
    SiteSetting.guidelines_topic_id = Fabricate(:post).topic_id
    checklist.open
    expect(checklist).to have_consistent_action_colors
    checklist.follow_guidelines
    expect(page).to have_current_path("/guidelines")
    checklist.open
    expect(checklist).to have_consistent_action_colors
    checklist.toggle("Read community guidelines")
    expect(checklist).to have_completed_item("Read community guidelines")
    expect(checklist).to have_consistent_action_colors
    page.refresh
    expect(checklist).to have_completed_item("Read community guidelines")
    expect(checklist).to have_consistent_action_colors
    checklist.toggle("Read community guidelines")
    expect(checklist).to have_progress("0 of 3 complete")
    expect(checklist).to have_consistent_action_colors
  end

  it "lets mobile members dismiss an untouched checklist" do
    page.current_window.resize_to(390, 844)
    checklist.open
    expect(checklist).to have_responsive_layout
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
