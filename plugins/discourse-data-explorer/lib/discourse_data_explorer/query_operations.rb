# frozen_string_literal: true

module DiscourseDataExplorer
  module QueryOperations
    class Failure < StandardError
      attr_reader :code, :details

      def initialize(code, **details)
        @code = code
        @details = details
        super(code.to_s)
      end
    end

    module_function

    def find_visible!(id, guardian:, admin: false)
      guardian.ensure_is_admin! if admin
      query = Query.find(id)
      if query.hidden || (!admin && !guardian.user_can_access_query?(query))
        raise Failure.new(:query_not_found)
      end
      query
    rescue ActiveRecord::RecordNotFound
      raise Failure.new(:query_not_found)
    end

    def create!(guardian:, fields:, audit: {})
      guardian.ensure_is_admin!
      validate_fields!(fields)
      validate_groups!(fields["group_ids"])
      Query.transaction do
        result = CreateQuery.call(guardian:, params: fields)
        raise Failure.new(:invalid_fields) if result.failure?

        log_change(guardian, "created", result.query, fields:, audit:)
        result.query
      end
    end

    def update!(id:, guardian:, fields:, audit: {})
      query = find_visible!(id, guardian:, admin: true)
      query_params = fields.except("group_ids")
      raise Failure.new(:no_changes) if fields.empty?
      validate_fields!(fields)
      validate_groups!(fields["group_ids"])
      query.with_lock do
        raise Failure.new(:query_not_found) if query.hidden

        QueryUpdater.update(query:, query_params:, group_ids: fields["group_ids"])
        log_change(guardian, "updated", query, fields:, audit:)
      end
      query
    end

    def delete!(id:, guardian:, audit: {})
      query = find_visible!(id, guardian:, admin: true)
      query.with_lock do
        raise Failure.new(:query_not_found) if query.hidden

        QueryDestroyer.destroy(query:)
        log_change(guardian, "deleted", query, fields: {}, audit:)
      end
      query
    end

    def run(id:, guardian:, params: nil, explain: false, limit: nil)
      query = find_visible!(id, guardian:)
      QueryRunRateLimiter.perform!(query_id: query.id)
      query.record_run!
      result =
        QueryRunner.run(
          query,
          params,
          current_user: guardian.user,
          explain:,
          limit:
            (
              if limit == "ALL"
                QUERY_RESULT_MAX_LIMIT
              else
                limit || SiteSetting.data_explorer_query_result_limit
              end
            ),
        )
      if result[:error]
        raise Failure.new(:query_failed, message: QueryErrorFormatter.message(result[:error]))
      end
      result
    end

    def validate_fields!(arguments)
      fields = arguments.slice("name", "sql", "description")
      if fields.values.any? { |value| value.include?("\0") } ||
           fields.slice("name", "sql").values.any?(&:blank?)
        raise Failure.new(:invalid_fields)
      end
    end

    def validate_groups!(group_ids)
      return unless group_ids

      unless Group.where(id: group_ids).count == group_ids.uniq.size
        raise Failure.new(:groups_not_found)
      end
    end

    def log_change(guardian, action, query, fields:, audit:)
      details = {
        query_id: query.id,
        fields: fields.keys & %w[name sql description group_ids],
        **audit,
      }
      details[:group_ids] = fields["group_ids"] if fields.key?("group_ids")
      StaffActionLogger.new(guardian.user).log_custom("data_explorer_query_#{action}", details)
    end
  end
end
