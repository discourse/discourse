# frozen_string_literal: true

describe "Admin dashboard Support section" do
  fab!(:admin)
  fab!(:support_category)
  fab!(:author) { Fabricate(:user, trust_level: TrustLevel[1]) }
  fab!(:staff_replier, :moderator)
  fab!(:member_replier) { Fabricate(:user, trust_level: TrustLevel[2]) }

  let(:dashboard) { PageObjects::Pages::AdminDashboard.new }
  let(:support) { PageObjects::Components::AdminDashboardSupport.new }
  let(:support_prefix) { "admin_js.admin.dashboard.sections.support" }

  before do
    SiteSetting.solved_enabled = true

    # Resolved: staff makes the first reply, which is accepted as the solution.
    resolved = Fabricate(:topic, category: support_category, user: author)
    Fabricate(:post, topic: resolved, user: author)
    staff_answer = Fabricate(:post, topic: resolved, user: staff_replier)
    Fabricate(:solved_topic, topic: resolved, answer_post: staff_answer)

    # In progress: a member has replied but nothing is accepted.
    in_progress = Fabricate(:topic, category: support_category, user: author)
    Fabricate(:post, topic: in_progress, user: author)
    Fabricate(:post, topic: in_progress, user: member_replier)

    # Unanswered: only the opening post.
    unanswered = Fabricate(:topic, category: support_category, user: author)
    Fabricate(:post, topic: unanswered, user: author)

    sign_in(admin)
  end

  it "shows support analytics for the community's support topics" do
    dashboard.visit

    expect(support).to have_section
    expect(support).to have_headline(
      I18n.t("#{support_prefix}.headline.titles.resolution_rate_improved"),
      [
        I18n.t("#{support_prefix}.headline.summaries.more_answers_but_slower_replies"),
        I18n.t("#{support_prefix}.headline.cta.unanswered"),
      ].join(" "),
    )
    expect(support).to have_kpi(I18n.t("#{support_prefix}.kpi.resolution_rate.label"))
    expect(support).to have_kpi(I18n.t("#{support_prefix}.kpi.staff_involvement.label"))
    expect(support).to have_kpi(I18n.t("#{support_prefix}.kpi.avg_first_reply.label"))

    expect(support).to have_topic_outcome(
      I18n.t("#{support_prefix}.outcomes.resolved.label"),
      count: 1,
    )
    expect(support).to have_topic_outcome(
      I18n.t("#{support_prefix}.outcomes.in_progress.label"),
      count: 1,
    )
    expect(support).to have_topic_outcome(
      I18n.t("#{support_prefix}.outcomes.unanswered.label"),
      count: 1,
    )

    expect(support).to have_answerer(I18n.t("#{support_prefix}.answerers.staff"))
    expect(support).to have_answerer(I18n.t("#{support_prefix}.answerers.member"))

    expect(support).to have_response_time_bucket(
      I18n.t("#{support_prefix}.response_time.buckets.lt_1h"),
    )

    # With a single support category there is nothing to filter between.
    expect(support).to have_no_category_filter
  end

  context "with multiple support categories" do
    fab!(:other_support_category, :support_category)
    fab!(:moderator)

    it "saves an admin's category selection when the picker closes, and persists it across a refresh" do
      dashboard.visit
      expect(support).to have_category_filter
      expect(support).to have_no_selected_category(support_category)

      support.select_category(support_category)
      support.close_category_filter

      support.expand_category_filter
      expect(support).to have_selected_category(support_category)

      dashboard.visit

      support.expand_category_filter
      expect(support).to have_selected_category(support_category)
    end

    it "shows the parent category next to a selected support sub-category in the filter" do
      support_subcategory = Fabricate(:support_category, parent_category: support_category)

      dashboard.visit
      support.select_category(support_subcategory)
      support.close_category_filter

      support.expand_category_filter
      expect(support).to have_selected_category_with_parent(support_subcategory)
    end

    it "does not persist a moderator's category selection" do
      sign_in(moderator)

      dashboard.visit
      support.select_category(support_category)
      support.close_category_filter

      dashboard.visit
      support.expand_category_filter

      expect(support).to have_no_selected_category(support_category)
    end
  end
end
