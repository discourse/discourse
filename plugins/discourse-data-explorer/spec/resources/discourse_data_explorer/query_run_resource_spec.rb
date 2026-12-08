# frozen_string_literal: true

RSpec.describe DiscourseDataExplorer::QueryRunResource, type: :resource do
  fab!(:admin)

  it { is_expected.to declare_type(:query_runs) }
  it { is_expected.to declare_namespace("data-explorer") }
  it { is_expected.not_to be_addressable }

  it { is_expected.to expose(:limit, :explain, :params, :columns, :rows, :duration, :result_count) }
  it { is_expected.to expose(:relations, :colrender, :hidden_relations) }
  it { is_expected.to expose(:explain_plan).readable_by(admin.guardian).hidden_from(Guardian.new) }

  it "declares a to-one relationship to queries", :aggregate_failures do
    expect(resource.relationships.names).to contain_exactly("query")
    expect(resource.relationships.pick(["query"]).sole).to be_a(
      JsonApiKit::Declarations::Relationship::ToOne,
    ).and have_attributes(resource: DiscourseDataExplorer::QueryResource)
  end

  it "declares writable execution parameters", :aggregate_failures do
    expect(resource.writable_attributes.map(&:name)).to contain_exactly(
      "limit",
      "explain",
      "params",
    )
    expect(resource.writable_relationships.map(&:name)).to contain_exactly("query")
  end
end
