# frozen_string_literal: true

module DiscourseDataExplorer
  class QueryDetailsSerializer < QuerySerializer
    attributes :sql, :param_info, :created_at, :hidden

    def include_sql?
      scope&.is_admin?
    end

    def param_info
      object&.params&.uniq { |p| p.identifier }&.map { |p| p.to_hash(guardian: scope) }
    end
  end
end
