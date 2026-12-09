# frozen_string_literal: true

RSpec.describe MemberOnboarding::Reporting do
  fab!(:user)
  fab!(:other_user, :user)

  let(:seeds) { MemberOnboarding::Item.where.not(seed_key: nil).index_by(&:seed_key) }
  let(:default_items) { seeds.values_at("profile_picture", "profile", "guidelines") }

  def update(for_user, **params)
    MemberOnboarding::UpdateProgress.call(params:, guardian: for_user.guardian)
  end

  before { SiteSetting.enable_member_onboarding = true }

  describe ".summary" do
    it "counts each milestone once across reversals and dismissal" do
      update(user)
      update(user)
      default_items.each { |item| update(user, item_id: item.id, completed: true) }
      update(user, item_id: seeds["profile"].id, completed: false)
      update(user, dismissed: true)
      update(other_user, dismissed: true)

      expect(described_class.summary).to eq(
        "seen" => 2,
        "engaged" => 1,
        "clicked" => 0,
        "clicked_all" => 0,
        "completed" => 1,
        "dismissed" => 2,
        "dismissed_without_completion" => 1,
      )
    end

    it "does not count members who were never shown the checklist" do
      user.member_onboarding_user_items.create!(
        item_id: seeds["profile"].id,
        first_completed_at: Time.zone.now,
      )

      expect(described_class.summary["seen"]).to eq(0)
    end

    it "counts clicks separately from completions, once per member" do
      update(user, clicked_item_id: seeds["profile"].id)
      update(user, clicked_item_id: seeds["profile"].id)

      expect(described_class.summary).to include("clicked" => 1, "clicked_all" => 0, "engaged" => 0)

      default_items.each { |item| update(user, clicked_item_id: item.id) }
      update(other_user, clicked_item_id: seeds["profile"].id)
      update(other_user, item_id: seeds["profile"].id, completed: true)
      update(other_user, item_id: seeds["profile"].id, completed: false)

      expect(described_class.summary).to include(
        "seen" => 2,
        "clicked" => 2,
        "clicked_all" => 1,
        "engaged" => 1,
      )
    end

    it "keeps click and completion activity in the first-display cohort" do
      freeze_time(Time.utc(2026, 1, 1)) { update(user) }
      freeze_time(Time.utc(2026, 2, 1)) do
        update(user, clicked_item_id: seeds["profile"].id)
        update(other_user, item_id: seeds["profile"].id, completed: true)
      end

      expect(described_class.summary(end_date: Time.utc(2026, 1, 31).end_of_day)).to include(
        "seen" => 1,
        "clicked" => 1,
      )
      expect(described_class.summary(start_date: Time.utc(2026, 2, 1))).to include(
        "seen" => 1,
        "clicked" => 0,
        "engaged" => 1,
      )
    end

    it "keeps counting members after the checklist is edited" do
      update(user, item_id: seeds["profile"].id, completed: true)
      MemberOnboarding::Item.update_all(position: nil)

      expect(described_class.summary).to include("seen" => 1, "engaged" => 1)
    end
  end

  describe ".statistics" do
    it "reports percentages and configuration categories without item content" do
      update(user, item_id: seeds["profile"].id, completed: true)
      update(other_user, dismissed: true)
      MemberOnboarding::Item.create!(
        position: 3,
        title: "Private title",
        description: "",
        link_type: "topic",
        url: "/t/private/123",
        button_text: "Go",
      )

      statistics = described_class.statistics

      expect(statistics).to include(
        "enabled" => 1,
        "engaged_percent" => 50.0,
        "completed_percent" => 0.0,
        "dismissed_percent" => 50.0,
        "default_profile_picture" => 1,
        "default_notifications" => 0,
        "custom_items" => 1,
        "custom_topic" => 1,
        "custom_account" => 0,
      )
      expect(statistics.values).to all(be_a(Numeric))
    end

    it "reports zero percentages without any impressions" do
      expect(described_class.statistics).to include(
        "seen" => 0,
        "engaged_percent" => 0.0,
        "dismissed_percent" => 0.0,
      )
    end

    it "reports the feature as disabled" do
      SiteSetting.enable_member_onboarding = false

      expect(described_class.statistics["enabled"]).to eq(0)
    end

    it "is exposed through the core stats without being exposed via the API" do
      expect(Stat.all_stats[:member_onboarding]).to include(checklist_enabled: 1, checklist_seen: 0)
      expect(Stat.api_stats.keys.grep(/member_onboarding/)).to eq([])
    end
  end

  describe "reports" do
    it "lists the milestones of the members first shown the checklist in the period" do
      update(user)

      report = Report.find("member_onboarding")

      expect(report.data).to include(
        { activity: I18n.t("reports.member_onboarding.metrics.seen"), count: 1 },
      )
      expect(report.data.size).to eq(MemberOnboarding::Reporting::METRICS.size)
      expect(report.totals_for_sample).to eq(false)
    end

    it "lists item clicks and completions, filtered by the first-display cohort" do
      freeze_time(Time.utc(2026, 1, 1)) do
        update(user, clicked_item_id: seeds["profile"].id)
        update(user, item_id: seeds["profile"].id, completed: true)
      end
      freeze_time(Time.utc(2026, 2, 1)) { update(other_user) }

      report =
        Report.find(
          "member_onboarding_items",
          start_date: Time.utc(2026, 1, 1),
          end_date: Time.utc(2026, 1, 31).end_of_day,
        )

      expect(report.data).to contain_exactly(
        { item: "Add a profile picture", clicked_count: 0, completed_count: 0 },
        { item: "Complete your profile", clicked_count: 1, completed_count: 1 },
        { item: "Read community guidelines", clicked_count: 0, completed_count: 0 },
      )
    end

    it "keeps history for removed items by id" do
      update(user, clicked_item_id: seeds["profile"].id)
      update(user, item_id: seeds["profile"].id, completed: true)
      MemberOnboarding::Item.update_all(position: nil)
      seeds["profile"].destroy!

      report = Report.find("member_onboarding_items")

      expect(report.data).to eq(
        [{ item: seeds["profile"].id.to_s, clicked_count: 1, completed_count: 1 }],
      )
    end
  end
end
