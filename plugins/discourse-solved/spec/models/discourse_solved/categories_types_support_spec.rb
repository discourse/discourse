# frozen_string_literal: true

require "rails_helper"

RSpec.describe DiscourseSolved::Categories::Types::Support do
  fab!(:admin)
  fab!(:category)

  describe ".enable_plugin" do
    before { SiteSetting.solved_enabled = false }

    it "enables the solved plugin" do
      described_class.enable_plugin
      expect(SiteSetting.solved_enabled).to eq(true)
    end
  end

  describe ".configure_site_settings" do
    before do
      SiteSetting.show_filter_by_solved_status = false
      SiteSetting.notify_on_staff_accept_solved = false
      SiteSetting.empty_box_on_unsolved = false
    end

    it "enables sensible defaults for support categories" do
      described_class.configure_site_settings(category, guardian: admin.guardian)

      expect(SiteSetting.show_filter_by_solved_status).to eq(true)
    end

    it "uses provided configuration_values over defaults" do
      described_class.configure_site_settings(
        category,
        guardian: admin.guardian,
        configuration_values: {
          "show_filter_by_solved_status" => false,
        },
      )

      expect(SiteSetting.show_filter_by_solved_status).to eq(false)
    end
  end

  describe ".configure_category" do
    fab!(:topic) { Fabricate(:topic, category: category) }
    fab!(:reply) { Fabricate(:post, topic: topic, post_number: 2) }

    before { SiteSetting.solved_enabled = true }

    it "enables accepted answers with Support defaults" do
      described_class.configure_category(category, guardian: admin.guardian)

      setting = category.reload.solved_category_setting
      expect(setting).to have_attributes(
        enable_accepted_answers: true,
        auto_close_hours: 48,
        notify_on_staff_accept_solved: true,
        empty_box_on_unsolved: true,
        shared_issues_enabled: true,
      )
      expect(category.enable_accepted_answers?).to eq(true)
      expect(category.solved_auto_close_hours).to eq(48)
      expect(category.notify_on_staff_accept_solved?).to eq(true)
      expect(category.empty_box_on_unsolved?).to eq(true)
      expect(category.shared_issues_enabled?).to eq(true)
    end

    it "allows accepting answers on the category" do
      expect(Guardian.new(admin).can_accept_answer?(topic, reply)).to eq(false)

      described_class.configure_category(category, guardian: admin.guardian)

      expect(Guardian.new(admin).can_accept_answer?(topic, reply)).to eq(true)
    end

    it "uses provided configuration_values over defaults" do
      described_class.configure_category(
        category,
        guardian: admin.guardian,
        configuration_values: {
          "solved_topics_auto_close_hours" => 72,
          "notify_on_staff_accept_solved" => false,
          "empty_box_on_unsolved" => false,
          "shared_issues_enabled" => false,
        },
      )

      expect(category.reload.solved_category_setting).to have_attributes(
        enable_accepted_answers: true,
        auto_close_hours: 72,
        notify_on_staff_accept_solved: false,
        empty_box_on_unsolved: false,
        shared_issues_enabled: false,
      )
    end

    it "preserves stored settings for omitted keys on subsequent updates" do
      described_class.configure_category(
        category,
        guardian: admin.guardian,
        configuration_values: {
          solved_topics_auto_close_hours: 72,
          notify_on_staff_accept_solved: false,
          empty_box_on_unsolved: false,
          shared_issues_enabled: false,
        },
      )

      described_class.configure_category(
        category.reload,
        guardian: admin.guardian,
        configuration_values: {
          notify_on_staff_accept_solved: true,
        },
      )

      expect(category.reload.solved_category_setting).to have_attributes(
        enable_accepted_answers: true,
        auto_close_hours: 72,
        notify_on_staff_accept_solved: true,
        empty_box_on_unsolved: false,
        shared_issues_enabled: false,
      )
    end

    it "keeps empty_box_on_unsolved false on new categories and preserves stored values when Horizon is the default theme" do
      SiteSetting.default_theme_id = Theme.horizon_theme.id

      described_class.configure_category(category, guardian: admin.guardian)

      expect(category.reload.solved_category_setting).to have_attributes(
        enable_accepted_answers: true,
        auto_close_hours: 48,
        notify_on_staff_accept_solved: true,
        empty_box_on_unsolved: false,
        shared_issues_enabled: true,
      )

      category.solved_category_setting.update!(empty_box_on_unsolved: true)
      described_class.configure_category(
        category.reload,
        guardian: admin.guardian,
        configuration_values: {
          notify_on_staff_accept_solved: false,
        },
      )

      expect(category.reload.solved_category_setting).to have_attributes(
        enable_accepted_answers: true,
        notify_on_staff_accept_solved: false,
        empty_box_on_unsolved: true,
      )
    end

    it "does not clear caches when nothing changed" do
      described_class.configure_category(category, guardian: admin.guardian)
      Site.expects(:clear_cache).never

      described_class.configure_category(category.reload, guardian: admin.guardian)
    end

    it "returns newly configured values from read_category_settings within the same transaction" do
      expect(DiscourseSolved::AcceptedAnswerCache.allowed?(category.id)).to eq(false)

      ActiveRecord::Base.transaction(requires_new: true) do
        described_class.configure_category(
          category,
          guardian: admin.guardian,
          configuration_values: {
            solved_topics_auto_close_hours: 36,
            notify_on_staff_accept_solved: false,
            empty_box_on_unsolved: true,
            shared_issues_enabled: false,
          },
        )

        expect(described_class.read_category_settings(category)).to eq(
          solved_topics_auto_close_hours: 36,
          notify_on_staff_accept_solved: false,
          empty_box_on_unsolved: true,
          shared_issues_enabled: false,
        )
      end
    end

    it "works with unpermitted ActionController::Parameters" do
      described_class.configure_category(category, guardian: admin.guardian)
      params =
        ActionController::Parameters.new(
          solved_topics_auto_close_hours: "24",
          notify_on_staff_accept_solved: "false",
        )

      described_class.configure_category(
        category.reload,
        guardian: admin.guardian,
        configuration_values: params,
      )

      expect(category.reload.solved_category_setting).to have_attributes(
        auto_close_hours: 24,
        notify_on_staff_accept_solved: false,
        empty_box_on_unsolved: true,
      )
    end
  end

  describe ".read_category_settings" do
    it "returns default values when no record exists" do
      expect(described_class.read_category_settings(category)).to eq(
        solved_topics_auto_close_hours: 0,
        notify_on_staff_accept_solved: false,
        empty_box_on_unsolved: false,
        shared_issues_enabled: true,
      )
    end

    it "returns persisted values from DiscourseSolved::CategorySetting" do
      DiscourseSolved::CategorySetting.create!(
        category:,
        enable_accepted_answers: true,
        auto_close_hours: 36,
        notify_on_staff_accept_solved: true,
        empty_box_on_unsolved: true,
        shared_issues_enabled: false,
      )

      expect(described_class.read_category_settings(category.reload)).to eq(
        solved_topics_auto_close_hours: 36,
        notify_on_staff_accept_solved: true,
        empty_box_on_unsolved: true,
        shared_issues_enabled: false,
      )
    end
  end

  describe "configuration_schema" do
    it "passes schema validation" do
      expect { described_class.validate_schema! }.not_to raise_error
    end

    it "declares solved settings under category_settings instead of category_custom_fields" do
      expect(described_class.configuration_schema[:category_custom_fields]).to be_nil
      expect(described_class.configuration_schema[:category_settings].keys).to include(
        :solved_topics_auto_close_hours,
        :notify_on_staff_accept_solved,
      )
    end

    context "when enable_solved_shared_issues is enabled" do
      before { SiteSetting.enable_solved_shared_issues = true }

      it "declares the shared issues toggle as a category setting" do
        keys = described_class.configuration_schema[:category_settings].keys
        expect(keys).to include(:shared_issues_enabled)
      end

      it "declares the shared issue label as a dependent site text" do
        label = described_class.configuration_schema[:site_texts]["js.solved.shared_issue.label"]
        expect(label[:label]).to be_present
        expect(label[:depends_on]).to eq("shared_issues_enabled")
      end
    end

    context "when enable_solved_shared_issues is disabled" do
      before { SiteSetting.enable_solved_shared_issues = false }

      it "omits the shared issues toggle from category settings" do
        keys = described_class.configuration_schema[:category_settings].keys
        expect(keys).not_to include(:shared_issues_enabled)
      end

      it "omits the shared issue label site text" do
        expect(described_class.configuration_schema[:site_texts]).not_to have_key(
          "js.solved.shared_issue.label",
        )
      end
    end

    context "when the Horizon theme is the site's default theme" do
      before { SiteSetting.default_theme_id = Theme.horizon_theme.id }

      it "omits the empty box on unsolved toggle from category settings" do
        keys = described_class.configuration_schema[:category_settings].keys
        expect(keys).not_to include(:empty_box_on_unsolved)
      end

      it "still passes schema validation" do
        expect { described_class.validate_schema! }.not_to raise_error
      end
    end

    context "when the Horizon theme is not the site's default theme" do
      before { SiteSetting.default_theme_id = Theme.foundation_theme.id }

      it "declares the empty box on unsolved toggle as a category setting" do
        keys = described_class.configuration_schema[:category_settings].keys
        expect(keys).to include(:empty_box_on_unsolved)
      end
    end
  end

  describe ".unconfigure_category" do
    before { described_class.configure_category(category, guardian: admin.guardian) }

    it "disables enable_accepted_answers on the category setting" do
      expect(category.enable_accepted_answers?).to eq(true)
      described_class.unconfigure_category(category, guardian: admin.guardian)
      expect(category.reload.enable_accepted_answers?).to eq(false)
      expect(category.solved_category_setting.enable_accepted_answers).to eq(false)
    end
  end

  describe ".find_matches" do
    fab!(:other_category, :category)

    before { described_class.configure_category(category, guardian: admin.guardian) }

    it "returns a relation for support categories" do
      matches = described_class.find_matches
      expect(matches).to be_a(ActiveRecord::Relation)
      expect(matches.to_a).to include(category)
      expect(matches.to_a).not_to include(other_category)
    end

    it "counts the support categories" do
      expect(Categories::TypeRegistry.counts[:support]).to eq(1)
    end
  end
end
