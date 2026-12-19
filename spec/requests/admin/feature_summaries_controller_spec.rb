# frozen_string_literal: true

RSpec.describe Admin::FeatureSummariesController do
  fab!(:admin)
  fab!(:moderator)
  fab!(:user)

  def summary(viewer, feature = "problem-checks")
    viewer ? sign_in(viewer) : sign_out
    get "/admin/feature-summaries/#{feature}.json"
    response.status == 200 ? response.parsed_body : response.status
  end

  def with_summary(moderator:)
    summary_class =
      Class.new(AdminFeatureSummaries::Base) do
        define_singleton_method(:moderator?) { moderator }
        def as_json(*) = { status: { state: "on", label: "On" } }
      end
    stub_const(Object, "TestFeatureSummary", summary_class) do
      AdminFeatureSummaries.register("test-feature", "TestFeatureSummary")
      yield
    ensure
      AdminFeatureSummaries.unregister("test-feature")
    end
  end

  describe "#show" do
    context "when the new admin navigation is on" do
      before { SiteSetting.admin_new_navigation = true }

      it "shows a summary to staff only" do
        expect(summary(admin)).to be_a(Hash)
        expect(summary(moderator)).to be_a(Hash)
        expect(summary(user)).to eq(404)
        expect(summary(nil)).to eq(404)
      end

      it "shows moderators only the summaries declared open to them" do
        with_summary(moderator: false) do
          expect(summary(admin, "test-feature")).to eq(
            "status" => {
              "state" => "on",
              "label" => "On",
            },
          )
          expect(summary(moderator, "test-feature")).to eq(404)
        end

        with_summary(moderator: true) do
          expect(summary(moderator, "test-feature")).to eq(
            "status" => {
              "state" => "on",
              "label" => "On",
            },
          )
        end
      end

      it "is not found for a feature without a summary" do
        expect(summary(admin, "branding")).to eq(404)
      end

      it "lists the features whose summary moderators see" do
        with_summary(moderator: false) do
          expect(AdminFeatureSummaries.moderator_features).to eq(["problem-checks"])
        end
      end
    end

    context "when the new admin navigation is off" do
      it "is not found for anyone" do
        [admin, moderator, user, nil].each { |viewer| expect(summary(viewer)).to eq(404) }
      end

      it "still follows a permalink for the path" do
        Permalink.create!(
          url: "/admin/feature-summaries/problem-checks",
          external_url: "https://example.com/p",
        )
        sign_in(admin)

        get "/admin/feature-summaries/problem-checks"

        expect(response).to redirect_to("https://example.com/p")
      end
    end
  end

  describe "Backups" do
    before { SiteSetting.admin_new_navigation = true }

    it "says whether backups run, where they go and lists the latest" do
      SiteSetting.backup_frequency = 3
      store = BackupRestore::BackupStore.create
      store.stubs(:files).returns(
        [BackupFile.new(filename: "site-2026.tar.gz", size: 2048, last_modified: 1.day.ago)],
      )
      store.stubs(:stats).returns(used_bytes: 2048, free_bytes: nil, count: 1)
      BackupRestore::BackupStore.stubs(:create).returns(store)

      body = summary(admin, "backups")

      expect(body).to include(
        "status" => {
          "state" => "on",
          "label" => I18n.t("admin_feature_summaries.backups.status.automatic", count: 3),
        },
        "facts" => [
          {
            "label" => I18n.t("admin_feature_summaries.backups.location"),
            "value" => I18n.t("admin_feature_summaries.backups.locations.local"),
          },
        ],
        "links" => [
          {
            "label" => I18n.t("admin_feature_summaries.backups.settings"),
            "url" => "/admin/features/advanced/backups/settings",
          },
        ],
      )
      expect(body.dig("numbers", 0, "items").pluck("value", "formatted", "url")).to eq(
        [[1, nil, "/admin/features/advanced/backups/backups"], [2048, "2 KB", nil]],
      )
      expect(body["activity"]).to include(
        "url" => "/admin/features/advanced/backups/backups",
        "items" => [include("label" => "site-2026.tar.gz")],
      )
    end

    it "says when backups are off" do
      SiteSetting.enable_backups = false

      expect(summary(admin, "backups").dig("status", "state")).to eq("off")
    end

    it "is for admins only" do
      expect(summary(moderator, "backups")).to eq(404)
      expect(AdminFeatureSummaries.moderator_features).not_to include("backups")
    end

    it "is not found for anyone when the new admin navigation is off" do
      SiteSetting.admin_new_navigation = false

      [admin, moderator, user, nil].each { |viewer| expect(summary(viewer, "backups")).to eq(404) }
    end
  end

  describe "Problem checks" do
    before { SiteSetting.admin_new_navigation = true }

    it "counts problems by priority, for moderators too" do
      Fabricate(:admin_notice, identifier: "one", priority: "high")
      Fabricate(:admin_notice, identifier: "two", priority: "low")
      Fabricate(:admin_notice, identifier: "three", priority: "low")

      body = summary(moderator)

      expect(body["status"]).to eq(
        "state" => "error",
        "label" => I18n.t("admin_feature_summaries.problem_checks.status.problems", count: 3),
      )
      expect(body.dig("numbers", 0, "items").pluck("value", "url")).to eq(
        [
          [1, "/admin/features/advanced/problem-checks/problems"],
          [2, "/admin/features/advanced/problem-checks/problems"],
        ],
      )
    end

    it "is all clear without problems" do
      expect(summary(admin)).to include(
        "status" => {
          "state" => "on",
          "label" => I18n.t("admin_feature_summaries.problem_checks.status.clear"),
        },
      )
    end
  end
end
