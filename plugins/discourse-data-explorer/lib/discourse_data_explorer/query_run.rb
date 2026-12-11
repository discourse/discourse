# frozen_string_literal: true

module DiscourseDataExplorer
  class QueryRun < Data.define(:id, :query_id, :limit, :explain, :result)
    class ExecutionError < JsonApiKit::Error
      def status = "422"

      def title = "Query execution failed"
    end

    %i[
      columns
      rows
      params
      duration
      result_count
      relations
      colrender
      hidden_relations
      error
    ].each { |name| define_method(name) { result[name] } }

    def explain_plan = result[:explain]

    def succeeded? = error.nil?

    def hash = [self.class, id].hash

    def eql?(other) = other.instance_of?(self.class) && id.eql?(other.id)
  end
end
