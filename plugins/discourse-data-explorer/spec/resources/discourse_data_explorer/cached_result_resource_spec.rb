# frozen_string_literal: true

RSpec.describe DiscourseDataExplorer::CachedResultResource, type: :resource do
  it { is_expected.to declare_type(:cached_results) }
  it { is_expected.to declare_namespace("data-explorer") }

  it do
    is_expected.to expose(
      :columns,
      :rows,
      :params,
      :cached_at,
      :duration,
      :result_count,
      :default_limit,
      :relations,
      :colrender,
      :hidden_relations,
    )
  end

  it { is_expected.to filter_on(:params) }
end
