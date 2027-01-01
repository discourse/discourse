# frozen_string_literal: true

describe "Admin Dashboard Redesign | Engagement section" do
  fab!(:current_user, :admin)
  fab!(:moderator)

  fab!(:category_alpha) { Fabricate(:category, name: "Category Alpha") }
  fab!(:category_bravo) { Fabricate(:category, name: "Category Bravo") }
  fab!(:category_dormant) { Fabricate(:category, name: "Category Dormant") }
  fab!(:category_delta) { Fabricate(:category, name: "Category Delta") }
  fab!(:category_charlie) do
    Fabricate(:category, name: "Category Charlie", parent_category: category_delta)
  end

  let(:dashboard) { PageObjects::Pages::AdminDashboard.new }
  let(:engagement) { dashboard.engagement }

  before do
    AdminDashboardSectionConfiguration.update(
      [
        { id: "engagement", visible: true },
        { id: "highlights", visible: false },
        { id: "reports", visible: false },
        { id: "traffic", visible: false },
        { id: "search", visible: false },
      ],
      actor: current_user,
    )
    Fabricate(:topic, category: category_alpha, created_at: "2026-06-12")
    Fabricate(:topic, category: category_bravo, created_at: "2026-06-12")
    Fabricate(:topic, category: category_charlie, created_at: "2026-06-12")
    Jobs::MaintainCategoryActivityDailyRollups.new.execute
    sign_in(current_user)
  end

  # parity: dashboard.engagement.persists-s-activity-category-selection
  # parity: dashboard.engagement.parent-category-next-sub-category
  # parity: dashboard.engagement.saves-s-who-s-posting
  # parity: dashboard.engagement.adds-group-compare-groups-modal
  it "persists an admin's category, who's posting, and group selections across refreshes",
     time: Time.zone.local(2026, 6, 15, 12, 0, 0) do
    support_group = Fabricate(:group, name: "support")
    poster = Fabricate(:user, created_at: "2026-05-01")
    Fabricate(:group_user, group: support_group, user: poster)
    support_topic = Fabricate(:topic, category: category_alpha, created_at: "2026-06-12")
    Fabricate(:post, topic: support_topic, user: poster, created_at: "2026-06-12")

    dashboard.visit
    expect(dashboard).to have_section("engagement")
    expect(engagement).to have_activity_row(category_alpha)
    expect(engagement).to have_activity_row_with_parent(category_charlie)
    expect(engagement).to have_no_whos_posting_bar("support")

    engagement.deselect_activity_category(category_alpha)

    expect(engagement).to have_no_activity_row(category_alpha)
    expect(engagement).to have_activity_row(category_bravo)

    engagement.select_whos_posting_category(category_charlie)
    expect(engagement).to have_selected_whos_posting_category_with_parent(category_charlie)
    engagement.close_whos_posting_category_filter

    engagement.select_whos_posting_category(category_alpha)
    engagement.close_whos_posting_category_filter

    engagement.expand_whos_posting_category_filter
    expect(engagement).to have_selected_whos_posting_category(category_alpha)
    engagement.close_whos_posting_category_filter

    dashboard.visit

    expect(engagement).to have_activity_row(category_bravo)
    expect(engagement).to have_no_activity_row(category_alpha)
    expect(engagement).to have_activity_row_with_parent(category_charlie)

    engagement.expand_activity_category_filter
    expect(engagement).to have_selected_activity_category_with_parent(category_charlie)

    engagement.expand_whos_posting_category_filter
    expect(engagement).to have_selected_whos_posting_category(category_alpha)
    expect(engagement).to have_selected_whos_posting_category_with_parent(category_charlie)
    engagement.close_whos_posting_category_filter

    engagement.open_compare_groups_modal
    engagement.toggle_compare_groups_row("group:#{support_group.id}")
    engagement.apply_compare_groups

    expect(engagement).to have_whos_posting_bar("support")

    dashboard.visit

    expect(engagement).to have_whos_posting_bar("support")
  end

  # parity: dashboard.engagement.not-persist-moderator-s-activity
  # parity: dashboard.engagement.not-persist-moderator-s-who
  # parity: dashboard.engagement.not-persist-moderator-s-group
  it "does not persist a moderator's category, who's posting, or group selections",
     time: Time.zone.local(2026, 6, 15, 12, 0, 0) do
    support_group = Fabricate(:group, name: "support")
    poster = Fabricate(:user, created_at: "2026-05-01")
    Fabricate(:group_user, group: support_group, user: poster)
    Fabricate(:post, user: poster, created_at: "2026-06-12")
    sign_in(moderator)

    dashboard.visit
    expect(engagement).to have_activity_row(category_alpha)

    engagement.deselect_activity_category(category_alpha)
    expect(engagement).to have_no_activity_row(category_alpha)

    engagement.open_compare_groups_modal
    engagement.toggle_compare_groups_row("group:#{support_group.id}")
    engagement.apply_compare_groups
    expect(engagement).to have_whos_posting_bar("support")

    engagement.select_whos_posting_category(category_alpha)
    engagement.close_whos_posting_category_filter

    dashboard.visit

    expect(engagement).to have_activity_row(category_alpha)
    expect(engagement).to have_activity_row(category_bravo)

    engagement.expand_whos_posting_category_filter
    expect(engagement).to have_no_selected_whos_posting_category(category_alpha)

    expect(engagement).to have_no_whos_posting_bar("support")
  end

  # parity: dashboard.engagement.keeps-persisted-category-selected-even
  it "keeps a persisted category selected even when it has no activity in the period",
     time: Time.zone.local(2026, 6, 15, 12, 0, 0) do
    AdminDashboardSectionConfiguration.update_setting(
      section_id: "engagement",
      key: "activity_by_category",
      attrs: {
        category_ids: [category_alpha.id, category_dormant.id],
      },
    )

    dashboard.visit
    expect(dashboard).to have_section("engagement")

    expect(engagement).to have_activity_row(category_alpha)
    expect(engagement).to have_no_activity_row(category_dormant)

    engagement.expand_activity_category_filter

    expect(engagement).to have_selected_activity_category(category_alpha)
    expect(engagement).to have_selected_activity_category(category_dormant)
  end

  # parity: dashboard.engagement.engagement-up-every-engagement-metric
  it "shows that engagement is up when every engagement metric improves",
     time: Time.zone.local(2026, 6, 15, 12, 0, 0) do
    Fabricate(:user_visit_daily_rollup, date: Date.new(2026, 5, 1), dau: 1, mau: 2)
    Fabricate(:user_visit_daily_rollup, date: Date.new(2026, 6, 1), dau: 2, mau: 2)

    prior_engaged_user = Fabricate(:user, created_at: Time.zone.local(2026, 1, 1))
    Fabricate(
      :user_action,
      user: prior_engaged_user,
      action_type: UserAction::LIKE,
      created_at: Time.zone.local(2026, 5, 1),
    )

    2.times do
      current_engaged_user = Fabricate(:user, created_at: Time.zone.local(2026, 1, 1))
      Fabricate(
        :user_action,
        user: current_engaged_user,
        action_type: UserAction::LIKE,
        created_at: Time.zone.local(2026, 6, 1),
      )
    end

    Fabricate(:user, created_at: Time.zone.local(2026, 5, 1))
    Fabricate.times(2, :user, created_at: Time.zone.local(2026, 6, 1))
    Discourse.cache.clear

    dashboard.visit

    expect(engagement).to have_headline(
      "Engagement is up in the selected period",
      "Stickiness, daily engagement, and new signups have all improved, showing that more " \
        "members are joining and participating in your community.",
    )
  end
end
