# frozen_string_literal: true

module DiscourseDataExplorer
  class QueryController < ApplicationController
    requires_plugin PLUGIN_NAME

    before_action :set_group, only: %i[group_reports_index group_reports_show group_reports_run]
    before_action :set_query, only: %i[group_reports_show group_reports_run show public_run]
    before_action :ensure_admin

    skip_before_action :check_xhr, only: %i[show group_reports_run run public_run]
    skip_before_action :ensure_admin,
                       only: %i[group_reports_index group_reports_show group_reports_run public_run]

    INDEX_LIMIT = 50

    SORTABLE_COLUMNS = %w[name username last_run_at].freeze

    def index
      limit = INDEX_LIMIT
      offset = [params[:offset].to_i, 0].max
      filter = params[:filter]
      tag_names = QueryTag.normalize_all((params[:tags].presence || params[:tag]).to_s.split(","))

      order_column = SORTABLE_COLUMNS.include?(params[:order]) ? params[:order] : "last_run_at"
      order_direction = params[:ascending] == "true" ? :asc : :desc

      base_scope = DiscourseDataExplorer::Query.where(hidden: false).includes(:groups, :tags, :user)

      if order_column == "username"
        base_scope =
          base_scope.joins("LEFT JOIN users ON users.id = data_explorer_queries.user_id").order(
            Arel.sql("users.username #{order_direction}"),
          )
      else
        base_scope = base_scope.order(order_column => order_direction)
      end
      base_scope = base_scope.order(:id)

      if filter.present?
        sanitized_filter = "%#{Query.sanitize_sql_like(filter)}%"
        base_scope =
          base_scope.where(
            "data_explorer_queries.name ILIKE :filter OR data_explorer_queries.description ILIKE :filter",
            filter: sanitized_filter,
          )
      end

      base_scope = base_scope.filter_by_tags(tag_names) if tag_names.present?

      persisted_count = base_scope.count

      unpersisted_defaults =
        DiscourseDataExplorer::Query.unpersisted_defaults(search: filter, tags: tag_names)

      total_rows = persisted_count + unpersisted_defaults.size

      # A page of defaults can fill the limit without advancing the DB offset.
      defaults_offset =
        params[:defaults_offset]&.to_i || (offset.zero? ? 0 : unpersisted_defaults.size)
      defaults_offset = [defaults_offset, 0].max
      defaults_page = unpersisted_defaults.drop(defaults_offset).first(limit)
      persisted_page = base_scope.offset(offset).limit(limit - defaults_page.size).to_a
      queries = persisted_page + defaults_page
      next_offset = offset + persisted_page.size
      next_defaults_offset = defaults_offset + defaults_page.size
      more_defaults = next_defaults_offset < unpersisted_defaults.size

      json = serialize_data(queries, QuerySerializer, root: "queries")
      json["total_rows_queries"] = total_rows
      json["extras"] = { "tags" => DiscourseDataExplorer::Query.available_tags }

      if next_offset < persisted_count || more_defaults
        load_more_params = { offset: next_offset }
        load_more_params[:defaults_offset] = next_defaults_offset if next_offset.zero? ||
          more_defaults
        load_more_params[:filter] = filter if filter.present?
        load_more_params[:tags] = tag_names.join(",") if tag_names.present?
        load_more_params[:order] = order_column if order_column != "last_run_at"
        load_more_params[:ascending] = "true" if order_direction == :asc
        base_path = request.path.delete_suffix(".json")
        json["load_more_queries"] = "#{base_path}.json?#{load_more_params.to_query}"
      end

      render_json_dump(json)
    end

    def show
      check_xhr unless params[:export]

      if params[:export]
        response.headers["Content-Disposition"] = "attachment; filename=#{@query.slug}.dcquery.json"
        response.sending_file = true
      end

      return raise Discourse::NotFound if !guardian.user_can_access_query?(@query) || @query.hidden

      json = serialize_data(@query, QueryDetailsSerializer, root: nil)

      unless params[:export]
        cached = QueryRunner.cached_result(@query, params[:params], current_user:)
        json[:cached_result] = cached if cached
      end

      render_json_dump(query: json)
    end

    def groups
      render json: Group.all.select(:id, :name, :full_name).as_json(only: %i[id name full_name]),
             root: false
    end

    def tags
      render json: Query.available_tags, root: false
    end

    def group_reports_index
      return raise Discourse::NotFound unless guardian.user_is_a_member_of_group?(@group)

      respond_to do |format|
        format.json do
          queries = Query.for_group(@group)
          render_serialized(queries, QuerySerializer, root: "queries")
        end
      end
    end

    def group_reports_show
      if !guardian.group_and_user_can_access_query?(@group, @query) || @query.hidden
        return raise Discourse::NotFound
      end

      respond_to do |format|
        format.json do
          query_group = QueryGroup.find_by(query_id: @query.id, group_id: @group.id)

          render json: {
                   query: serialize_data(@query, QueryDetailsSerializer, root: nil),
                   query_group: serialize_data(query_group, QueryGroupSerializer, root: nil),
                 }
        end
      end
    end

    def group_reports_run
      if !guardian.group_and_user_can_access_query?(@group, @query) || @query.hidden
        return raise Discourse::NotFound
      end

      run
    end

    # Public GET endpoint to run a query by ID for users with access
    def public_run
      return raise Discourse::NotFound if !guardian.user_can_access_query?(@query) || @query.hidden

      typed = request.format.json? && params[:typed] == "true"
      raise Discourse::InvalidParameters.new(:download) if typed && params[:download]

      run(typed:)
    end

    def create
      CreateQuery.call(service_params.merge(params: create_params)) do
        on_success { |query:| render_serialized query, QueryDetailsSerializer, root: "query" }
        on_failed_policy(:can_create_query) { raise Discourse::InvalidAccess }
        on_failed_contract do |contract|
          raise Discourse::InvalidParameters.new(:name) if contract.errors.include?(:name)
          render_json_error(contract)
        end
        on_failed_policy(:requested_groups_exist) { raise Discourse::NotFound }
        on_model_errors(:query) { |query| render_json_error(query, type: :record_invalid) }
        on_exceptions(ActiveRecord::RecordInvalid) do |error|
          render_json_error(error, type: :record_invalid, status: 422)
        end
        on_failure { render(json: failed_json, status: :unprocessable_entity) }
      end
    end

    def generate_with_ai
      raise Discourse::NotFound unless AiQueryEnqueuer.enabled?
      RateLimiter.new(
        current_user,
        "data-explorer-ai-generate",
        10,
        1.minute,
        apply_limit_to_staff: true,
      ).performed!

      ai_description = params.require(:ai_description).strip
      if ai_description.length > 2000
        raise Discourse::InvalidParameters.new("ai_description is too long (max 2000 characters)")
      end

      generation_id = SecureRandom.hex
      existing_sql = params[:existing_sql]&.strip.presence

      AiQueryEnqueuer.enqueue(
        generation_id: generation_id,
        user: current_user,
        ai_description: ai_description,
        existing_sql: existing_sql,
      )

      render json: { generation_id: generation_id, status: "generating" }
    end

    def preview
      rate_limit_query_runs!

      sql = params.require(:sql)
      query = DiscourseDataExplorer::Query.new(sql:, name: params[:name].presence || "preview")

      explain = params[:explain] == "true"
      limit =
        fetch_limit_from_params(
          default: SiteSetting.data_explorer_query_result_limit,
          max: QUERY_RESULT_MAX_LIMIT,
        )

      result = QueryRunner.run(query, params[:params], current_user:, explain:, limit:)

      if result[:error]
        render json: format_query_error(result[:error]), status: :unprocessable_entity
      else
        render json: result
      end
    rescue MultiJson::ParseError
      render_invalid_json_params
    end

    def update
      UpdateQuery.call(
        service_params.merge(params: update_params, options: { restore_hidden: true }),
      ) do
        on_success { |query:| render_serialized query, QueryDetailsSerializer, root: "query" }
        on_failed_policy(:can_update_query) { raise Discourse::InvalidAccess }
        on_model_not_found(:query) { raise Discourse::NotFound }
        on_failed_contract { |contract| render_json_error(contract, type: :record_invalid) }
        on_failed_policy(:requested_groups_exist) { raise Discourse::NotFound }
        on_exceptions(ActiveRecord::RecordInvalid) do |error|
          render_json_error(error, type: :record_invalid, status: 422)
        end
        on_failure { render(json: failed_json, status: :unprocessable_entity) }
      end
    end

    def destroy
      DestroyQuery.call(service_params) do
        on_success { render json: { success: true, errors: [] } }
        on_failed_policy(:can_destroy_query) { raise Discourse::InvalidAccess }
        on_model_not_found(:query) { raise Discourse::NotFound }
        on_failure { render(json: failed_json, status: :unprocessable_entity) }
      end
    end

    def schema
      schema_version = DB.query_single("SELECT max(version) AS tag FROM schema_migrations").first
      if stale?(public: true, etag: schema_version, template: false)
        render json: DataExplorer.schema
      end
    end

    # Return value:
    # success - true/false. if false, inspect the errors value.
    # errors - array of strings.
    # params - hash. Echo of the query parameters as executed.
    # duration - float. Time to execute the query, in milliseconds, to 1 decimal place.
    # columns - array of strings. Titles of the returned columns, in order.
    # explain - string. (Optional - pass explain=true in the request) Postgres query plan, UNIX newlines.
    # rows - array of array of strings. Results of the query. In the same order as 'columns'.
    def run(typed: false)
      rate_limit_query_runs!

      query = Query.find(params[:id].to_i)
      query.record_run!

      explain = params[:explain] == "true"
      return run_download(query, explain:) if params[:download]

      check_xhr
      limit =
        fetch_limit_from_params(
          default: SiteSetting.data_explorer_query_result_limit,
          max: QUERY_RESULT_MAX_LIMIT,
        )

      result = QueryRunner.run(query, params[:params], current_user:, explain:, limit:, typed:)

      if result[:error]
        render json: format_query_error(result[:error]), status: :unprocessable_entity
      else
        render json: result
      end
    rescue MultiJson::ParseError
      render_invalid_json_params
    end

    private

    def create_params
      params.require(:query).permit(:name, :description, :sql, tags: [], group_ids: []).to_h
    end

    def update_params
      attributes = params.require(:query).to_unsafe_h
      attributes[:tags] ||= [] if attributes.key?(:tags_present)
      if attributes.key?(:group_ids) || attributes.key?(:group_ids_present)
        attributes[:group_ids] = Array.wrap(attributes[:group_ids]).compact_blank
      end
      attributes.merge(id: params[:id])
    end

    def rate_limit_query_runs!
      return if !is_api? && !is_user_api?

      QueryRunRateLimiter.perform!(query_id: params[:id])
    end

    def run_download(query, explain:)
      response.sending_file = true

      format = params[:format] == "csv" ? :csv : :json
      limit =
        if format == :csv
          csv_limit = fetch_int_from_params(:limit, default: QUERY_RESULT_MAX_LIMIT)
          [csv_limit, QUERY_RESULT_MAX_LIMIT].min
        else
          fetch_limit_from_params(
            default: SiteSetting.data_explorer_query_result_limit,
            max: QUERY_RESULT_MAX_LIMIT,
          )
        end

      result =
        QueryResultDownloader.download(
          query,
          params[:params],
          current_user:,
          explain:,
          limit:,
          format:,
        )

      if result[:error]
        return render json: format_query_error(result[:error]), status: :unprocessable_entity
      end

      content_disposition =
        "attachment; filename=#{query.slug}@#{Slug.for(Discourse.current_hostname, "discourse")}-#{Date.today}.dcqresult"

      respond_to do |f|
        f.json do
          response.headers["Content-Disposition"] = "#{content_disposition}.json"
          render json: result[:data]
        end
        f.csv do
          response.headers["Content-Disposition"] = "#{content_disposition}.csv"
          render plain: result[:data]
        end
      end
    rescue MultiJson::ParseError
      render_invalid_json_params
    end

    def format_query_error(err)
      { success: false, errors: [QueryErrorFormatter.message(err)] }
    end

    def render_invalid_json_params
      render json: {
               success: false,
               errors: ["Invalid JSON in params"],
             },
             status: :unprocessable_entity
    end

    def set_group
      @group = Group.find_by(name: params["group_name"])
    end

    def set_query
      @query = Query.find(params[:id])
      raise Discourse::NotFound unless @query
    end
  end
end
