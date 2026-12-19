# frozen_string_literal: true

module DiscourseDataExplorer
  class QueryRunResource < JsonApiKit::Resource
    RESULT_ROW_TYPE = ActiveSupportTypeExtensions.type(:array, element_type: :json)
    private_constant :RESULT_ROW_TYPE

    namespace "data-explorer"
    adapter JsonApiKit::Adapter
    addressable false

    attribute :limit, :integer, writable: true
    attribute :explain, :boolean, writable: true
    attribute :params, :hash, writable: true
    attribute :explain_plan, :string, nullable: true, readable: :is_admin?.to_proc
    attribute :columns, :array, element_type: :string
    attribute :rows, :array, element_type: RESULT_ROW_TYPE
    attribute :duration, :float
    attribute :result_count, :integer
    attribute :relations, :hash
    attribute :colrender, :hash
    attribute :hidden_relations, :hash

    has_one :query, writable: true
  end
end
