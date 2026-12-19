# frozen_string_literal: true

RSpec.describe DiscourseDataExplorer::QueryRunResource, type: :resource do
  fab!(:admin)

  it { is_expected.to declare_type(:query_runs) }
  it { is_expected.to declare_namespace("data-explorer") }
  it { is_expected.not_to be_addressable }

  it { is_expected.to expose(:limit, :explain, :params).writable }
  it { is_expected.to expose(:columns, :rows, :duration, :result_count) }
  it { is_expected.to expose(:relations, :colrender, :hidden_relations) }
  it { is_expected.to expose(:explain_plan).readable_by(admin.guardian).hidden_from(Guardian.new) }

  it { is_expected.to have_one(:query).writable }
end
