# frozen_string_literal: true

RSpec.describe DiscourseDataExplorer::Query do
  before { SiteSetting.data_explorer_enabled = true }

  describe ".find" do
    it "returns default queries with their automatic tags" do
      query = DiscourseDataExplorer::Query.find(-1)

      expect(query).to be_present
      expect(query.tag_names).to eq(%w[default users])
    end

    it "preserves additional tags while keeping the default tag mandatory" do
      query = DiscourseDataExplorer::Query.find(-1)
      query.save!
      DiscourseDataExplorer::QueryTag.sync!(query:, names: ["Staff"])

      expect(DiscourseDataExplorer::Query.find(-1).tag_names).to eq(%w[default users staff])

      DiscourseDataExplorer::QueryTag.sync!(query:, names: [])

      expect(DiscourseDataExplorer::Query.find(-1).tag_names).to eq(%w[default users])
    end
  end

  describe ".visible" do
    subject(:queries) { described_class.visible }

    fab!(:visible_query, :query)
    fab!(:hidden_query) { Fabricate(:query, hidden: true) }

    it "returns only visible queries" do
      expect(queries).to contain_exactly(visible_query)
    end
  end

  describe "#default?" do
    subject(:query) { described_class.new(id:) }

    context "when the ID is negative" do
      let(:id) { -1 }

      it { is_expected.to be_default }
    end

    context "when the ID is positive" do
      let(:id) { 1 }

      it { is_expected.not_to be_default }
    end

    context "when the ID is nil" do
      let(:id) { nil }

      it { is_expected.not_to be_default }
    end
  end

  describe "#tag_names" do
    it "includes automatic tags for bundled queries" do
      expect(DiscourseDataExplorer::Query.find(-42).tag_names).to eq(%w[default traffic])
    end
  end

  describe "unscoped .find" do
    it "returns default queries" do
      expect(DiscourseDataExplorer::Query.unscoped.find(-1)).to be_present
    end
  end

  describe "#record_run!" do
    it "keeps the default tag virtual after running a bundled query" do
      query = DiscourseDataExplorer::Query.find(-1)

      query.record_run!

      expect(query.tag_names).to eq(%w[default users])
      expect(query.tags).to be_empty
      expect(
        DiscourseDataExplorer::QueryTag.exists?(name: DiscourseDataExplorer::Query::DEFAULT_TAG),
      ).to eq(false)
    end

    it "counts the run against the latest version only" do
      query = Fabricate(:query, sql: "SELECT 1")
      query.update!(sql: "SELECT 2")
      query.record_version!(user: nil)

      query.record_run!

      expect(query.versions.order(:version_number).pluck(:run_count)).to eq([0, 1])
    end
  end

  describe "#definition_previously_changed?" do
    fab!(:query)

    it "is true after a save that changes the SQL" do
      query.update!(sql: "SELECT 2")

      expect(query.definition_previously_changed?).to eq(true)
    end

    it "is false after a save that only hides the query" do
      query.update!(hidden: true)

      expect(query.definition_previously_changed?).to eq(false)
    end
  end

  describe "#record_version!" do
    fab!(:admin)

    def recorded_versions(query)
      query.versions.order(:version_number).pluck(:version_number, :sql, :user_id)
    end

    it "records the definition of a new query as its first version" do
      query = Fabricate(:query, sql: "SELECT 1")

      query.record_version!(user: admin)

      expect(query.versions.sole).to have_attributes(
        version_number: 1,
        name: query.name,
        description: query.description,
        sql: "SELECT 1",
        user: admin,
      )
    end

    it "first records the earlier definition of a query that has no versions" do
      query = Fabricate(:query, sql: "SELECT 1")
      query.update!(sql: "SELECT 2")

      query.record_version!(user: admin)

      expect(recorded_versions(query)).to eq([[1, "SELECT 1", nil], [2, "SELECT 2", admin.id]])
    end

    it "keeps only the latest versions" do
      query = Fabricate(:query, sql: "SELECT 1")
      query.record_version!(user: admin)

      stub_const(DiscourseDataExplorer::QueryVersion, :MAX_PER_QUERY, 2) do
        [2, 3].each do |number|
          query.update!(sql: "SELECT #{number}")
          query.record_version!(user: admin)
        end
      end

      expect(recorded_versions(query)).to eq([[2, "SELECT 2", admin.id], [3, "SELECT 3", admin.id]])
    end
  end

  describe "#restore_version!" do
    fab!(:admin)
    fab!(:query) { Fabricate(:query, name: "Signups", description: "Per day", sql: "SELECT 1") }

    before do
      query.update!(name: "Signups by week", description: "Per week", sql: "SELECT 2")
      query.record_version!(user: admin)
    end

    it "restores the definition and records it as a new version" do
      query.restore_version!(query.versions.find_by(version_number: 1), user: admin)

      expect(query.reload).to have_attributes(
        name: "Signups",
        description: "Per day",
        sql: "SELECT 1",
      )
      expect(query.versions.order(:version_number).pluck(:version_number, :sql)).to eq(
        [[1, "SELECT 1"], [2, "SELECT 2"], [3, "SELECT 1"]],
      )
    end

    it "records no version when the definition is already current" do
      expect {
        query.restore_version!(query.versions.find_by(version_number: 2), user: admin)
      }.not_to change { query.versions.count }
    end
  end

  describe ".unpersisted_defaults" do
    it "assigns and filters by the default tag" do
      defaults = DiscourseDataExplorer::Query.unpersisted_defaults(tag: "default")

      expect(defaults).to be_present
      expect(defaults.map(&:tag_names)).to all(include("default"))
      expect(DiscourseDataExplorer::Query.unpersisted_defaults(tag: "Custom")).to be_empty
    end

    it "filters by automatic tags" do
      defaults = DiscourseDataExplorer::Query.unpersisted_defaults(tags: %w[default traffic])

      expect(defaults.map(&:id)).to contain_exactly(-20, -42, -43, -44)
      expect(defaults.map(&:tag_names)).to all(eq(%w[default traffic]))
    end

    it "tags content queries" do
      defaults = DiscourseDataExplorer::Query.unpersisted_defaults(tag: "content")

      expect(defaults.map(&:id)).to contain_exactly(-4, -5, -17, -18, -21, -22, -23, -28, -30)
    end

    it "tags engagement queries" do
      defaults = DiscourseDataExplorer::Query.unpersisted_defaults(tag: "engagement")

      expect(defaults.map(&:id)).to contain_exactly(-2, -8, -11, -24, -25, -26, -29, -36)
    end
  end
end
