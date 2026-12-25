# frozen_string_literal: true

module DiscourseDataExplorer
  class CachedResultResource < JsonApiKit::Resource
    RESULT_ROW_TYPE = ActiveSupportTypeExtensions.type(:array, element_type: :json)
    private_constant :RESULT_ROW_TYPE

    namespace "data-explorer"
    adapter Adapters::CachedResults

    attribute(:columns, :array, element_type: :string) { it[:columns] }
    attribute(:rows, :array, element_type: RESULT_ROW_TYPE) { it[:rows] }
    attribute(:params, :hash) { it[:params] }
    attribute(:cached_at, :datetime) { it[:cached_at] }
    attribute(:duration, :float) { it[:duration] }
    attribute(:result_count, :integer) { it[:result_count] }
    attribute(:default_limit, :integer) { it[:default_limit] }
    attribute(:relations, :hash) { it[:relations] }
    attribute(:colrender, :hash) { it[:colrender] }
    attribute(:hidden_relations, :hash) { it[:hidden_relations] }

    filter :params do |selection, value|
      selection.with_params(value)
    end
  end
end
