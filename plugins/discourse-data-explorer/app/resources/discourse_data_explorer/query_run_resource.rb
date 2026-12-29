# frozen_string_literal: true

module DiscourseDataExplorer
  class QueryRunResource < JsonApiKit::Resource
    namespace "data-explorer"
    adapter JsonApiKit::Adapter
    addressable false

    attribute :limit, :integer, writable: true
    attribute :explain, :boolean, writable: true
    attribute :params, :hash, writable: true
    attribute :explain_plan, readable: :is_admin?.to_proc
    attribute :columns
    attribute :rows
    attribute :duration
    attribute :result_count
    attribute :relations
    attribute :colrender
    attribute :hidden_relations

    has_one :query, writable: true
  end
end
