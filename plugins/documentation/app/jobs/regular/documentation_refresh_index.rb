# frozen_string_literal: true

module Jobs
  class DocumentationRefreshIndex < ::Jobs::Base
    def execute(args)
      category_id = args[:category_id]
      raise Discourse::InvalidParameters.new(:category_id) if category_id.blank?

      Documentation::IndexStructureRefresher.call(params: { category_id: category_id })
    end
  end
end
