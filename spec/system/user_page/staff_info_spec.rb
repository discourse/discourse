# frozen_string_literal: true

describe "Viewing user staff info as an admin" do
  fab!(:user)
  fab!(:admin)
  let(:user_page) { PageObjects::Pages::User.new }

  before { sign_in(admin) }

  it "switches from profile navigation to admin navigation and back" do
    SiteSetting.navigation_menu = "sidebar"
    sidebar = PageObjects::Components::NavigationMenu::Sidebar.new

    visit("/u/#{user.username}/summary")
    expect(user_page).to have_primary_navigation_item("summary")
    find(".controls .user-admin").click

    expect(page).to have_current_path(
      "/admin/features/members/users/all-users/#{user.id}/#{user.username_lower}",
    )
    expect(page).to have_css(".display-row.username")
    expect(sidebar).to have_panel_header

    sidebar.click_back_to_forum
    expect(page).to have_current_path("/u/#{user.username}/summary")
    expect(user_page).to have_primary_navigation_item("summary")
    expect(sidebar).to have_no_panel_header
  end

  context "for warnings" do
    fab!(:topic) { Fabricate(:private_message_topic, user: admin, recipient: user) }
    fab!(:user_warning) { UserWarning.create!(user: user, created_by: admin, topic: topic) }

    it "shows the user's warning link and count" do
      user_page.visit(user).click_staff_info_warnings_link(user, warnings_count: 1)

      expect(user_page).to have_warning_messages_path(user)
    end
  end

  context "for silencings" do
    fab!(:silencing) do
      Fabricate(:user_history, action: UserHistory.actions[:silence_user], target_user: user)
    end
    it "shows the user's silencing link and count" do
      user_page.visit(user)
      silencings_counters = page.find(".staff-counters .silencings")
      expect(silencings_counters).to have_text("1")

      user_page.click_staff_info_silencings_link
      expect(user_page).to have_current_path(
        "/admin/features/moderation/logs-and-screening/staff-actions",
        ignore_query: true,
      )

      current_url = user_page.current_url
      uri = URI.parse(current_url)
      filters = JSON.parse(URI.decode_www_form(uri.query).to_h["filters"])

      expect(filters["target_user"]).to eq(user.username)
      expect(filters["action_name"]).to eq("silence_user")
    end
  end

  context "for flags given" do
    fab!(:flagged_post) { Fabricate(:post, user: admin) }

    before do
      Group.refresh_automatic_groups!
      PostActionCreator.create(user, flagged_post, :inappropriate)
    end

    it "shows count and links to review queue filtered by flagger" do
      user_page.visit(user)

      expect(user_page).to have_staff_counter_flags_given(count: 1)

      user_page.click_staff_info_flags_given_link

      expect(page).to have_current_path(%r{/review})
      expect(page).to have_current_path(/flagged_by=#{user.username}/)
      expect(page).to have_current_path(/status=problem_confirmed/)
    end
  end

  context "for flags" do
    fab!(:reviewable_flagged_post) { Fabricate(:reviewable_flagged_post, target_created_by: user) }
    fab!(:reviewable_queued_post) { Fabricate(:reviewable_queued_post, target_created_by: user) }

    let(:review_page) { PageObjects::Pages::Review.new }

    it "shows count and links to review queue for all reviewable types" do
      user_page.visit(user)

      expect(user_page).to have_staff_counter_flags(count: 2)

      user_page.click_staff_info_flags_link

      expect(review_page).to have_reviewables([reviewable_flagged_post, reviewable_queued_post])
    end
  end
end
