# frozen_string_literal: true

describe DiscourseDataExplorer::QueryUpdater do
  it "invalidates cached results only after the outer transaction commits" do
    query = Fabricate(:query)
    user = Fabricate(:admin)
    cached = { "columns" => ["value"], "rows" => [[1]] }
    DiscourseDataExplorer::QueryResultCache.write(query.id, user, {}, cached)

    DiscourseDataExplorer::Query.transaction do
      described_class.update(query:, query_params: { sql: "SELECT 2 AS value" })
      expect(DiscourseDataExplorer::QueryResultCache.read(query.id, user, {})).to include(cached)
    end
    expect(DiscourseDataExplorer::QueryResultCache.read(query.id, user, {})).to be_nil

    DiscourseDataExplorer::QueryResultCache.write(query.id, user, {}, cached)
    DiscourseDataExplorer::Query.transaction do
      described_class.update(query:, query_params: { sql: "SELECT 3 AS value" })
      raise ActiveRecord::Rollback
    end
    expect(query.reload.sql).to eq("SELECT 2 AS value")
    expect(DiscourseDataExplorer::QueryResultCache.read(query.id, user, {})).to include(cached)
  end

  it "records a version for the user who changed the definition" do
    query = Fabricate(:query)
    user = Fabricate(:admin)

    described_class.update(query:, query_params: { sql: "SELECT 2 AS value" }, user:)

    expect(query.versions.order(:version_number).last).to have_attributes(
      sql: "SELECT 2 AS value",
      user:,
    )
  end

  it "records no version when the definition is unchanged" do
    query = Fabricate(:query)

    expect { described_class.update(query:, query_params: {}, group_ids: []) }.not_to change {
      query.versions.count
    }
  end
end
