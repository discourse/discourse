# frozen_string_literal: true

module Discourse
  module ParameterLimits
    class Exceeded < StandardError
    end

    Budget = Data.define(:max_depth, :max_array_length, :max_nodes, :max_multiparameter_keys)
    RouteBudget = Data.define(:method, :path_pattern, :budget)

    DEFAULT_MAX_DEPTH = 32
    DEFAULT_MAX_ARRAY_LENGTH = 1_000
    DEFAULT_MAX_NODES = 4_000
    DEFAULT_MAX_MULTIPARAMETER_KEYS = 20

    MULTIPARAMETER_KEY_PATTERN = /\(\d+[if]?\)\z/

    S3_COMPLETE_MULTIPART_BUDGET =
      Budget.new(
        max_depth: 10,
        max_array_length: 10_000,
        max_nodes: 40_000,
        max_multiparameter_keys: DEFAULT_MAX_MULTIPARAMETER_KEYS,
      )

    BULK_ID_BUDGET =
      Budget.new(
        max_depth: 16,
        max_array_length: 10_000,
        max_nodes: 12_000,
        max_multiparameter_keys: DEFAULT_MAX_MULTIPARAMETER_KEYS,
      )

    ROUTE_BUDGETS = [
      RouteBudget.new(
        method: "POST",
        path_pattern: %r{\A/(?:uploads|admin/backups)/complete-multipart(?:\.json)?\z},
        budget: S3_COMPLETE_MULTIPART_BUDGET,
      ),
      RouteBudget.new(
        method: "POST",
        path_pattern: %r{\A/categories/search(?:\.json)?\z},
        budget: BULK_ID_BUDGET,
      ),
      RouteBudget.new(
        method: "POST",
        path_pattern: %r{\A/t/\d+/(?:move-posts|change-owner)(?:\.json)?\z},
        budget: BULK_ID_BUDGET,
      ),
      RouteBudget.new(
        method: "PUT",
        path_pattern: %r{\A/posts/merge_posts(?:\.json)?\z},
        budget: BULK_ID_BUDGET,
      ),
      RouteBudget.new(
        method: "DELETE",
        path_pattern: %r{\A/posts/destroy_many(?:\.json)?\z},
        budget: BULK_ID_BUDGET,
      ),
      RouteBudget.new(
        method: "PUT",
        path_pattern: %r{\A/topics/bulk(?:\.json)?\z},
        budget: BULK_ID_BUDGET,
      ),
    ].freeze

    def self.default_max_depth
      positive_setting(GlobalSetting.max_param_depth, DEFAULT_MAX_DEPTH)
    end

    def self.default_budget
      Budget.new(
        max_depth: default_max_depth,
        max_array_length:
          positive_setting(GlobalSetting.max_param_array_length, DEFAULT_MAX_ARRAY_LENGTH),
        max_nodes: positive_setting(GlobalSetting.max_param_nodes, DEFAULT_MAX_NODES),
        max_multiparameter_keys:
          positive_setting(GlobalSetting.max_multiparameter_keys, DEFAULT_MAX_MULTIPARAMETER_KEYS),
      )
    end

    def self.budget_for(request)
      method = request.request_method.to_s.upcase
      path = normalized_app_path(request)
      matched =
        ROUTE_BUDGETS.find { |entry| entry.method == method && entry.path_pattern.match?(path) }
      return default_budget unless matched

      max_multiparam =
        positive_setting(GlobalSetting.max_multiparameter_keys, DEFAULT_MAX_MULTIPARAMETER_KEYS)
      matched.budget.with(max_multiparameter_keys: max_multiparam)
    end

    def self.validate!(root, budget: default_budget)
      return 0 unless root.is_a?(Hash) || root.is_a?(Array)

      nodes = 0
      multiparam_keys = 0
      stack = [[root, 1]]

      while (frame = stack.pop)
        current, depth = frame
        raise Exceeded, "Parameter nesting depth exceeded" if depth > budget.max_depth

        nodes += 1
        raise Exceeded, "Parameter node count exceeded" if nodes > budget.max_nodes

        if current.is_a?(Array)
          if current.length > budget.max_array_length
            raise Exceeded, "Parameter array length exceeded"
          end

          current.each do |element|
            if element.is_a?(Hash) || element.is_a?(Array)
              stack << [element, depth + 1]
            else
              nodes += 1
              raise Exceeded, "Parameter node count exceeded" if nodes > budget.max_nodes
            end
          end
        else
          current.each do |key, value|
            if (key.is_a?(String) || key.is_a?(Symbol)) &&
                 MULTIPARAMETER_KEY_PATTERN.match?(key.to_s)
              multiparam_keys += 1
              if multiparam_keys > budget.max_multiparameter_keys
                raise Exceeded, "Multiparameter key count exceeded"
              end
            end

            if value.is_a?(Hash) || value.is_a?(Array)
              stack << [value, depth + 1]
            else
              nodes += 1
              raise Exceeded, "Parameter node count exceeded" if nodes > budget.max_nodes
            end
          end
        end
      end

      multiparam_keys
    end

    def self.normalized_app_path(request)
      path = request.path_info.to_s
      if request.script_name.to_s.empty? && Discourse.base_path.present? &&
           path.start_with?(Discourse.base_path)
        path = path.delete_prefix(Discourse.base_path)
      end
      path = path.chomp("/") if path.length > 1
      path
    end
    private_class_method :normalized_app_path

    def self.positive_setting(raw, fallback)
      value = raw.to_i
      value > 0 ? value : fallback
    end
    private_class_method :positive_setting

    module RequestExtension
      QUERY_VALIDATED_ENV_KEY = "discourse.param_limits.query_validated"
      QUERY_MULTIPARAM_ENV_KEY = "discourse.param_limits.query_multiparam_count"
      REQUEST_VALIDATED_ENV_KEY = "discourse.param_limits.request_validated"
      REQUEST_MULTIPARAM_ENV_KEY = "discourse.param_limits.request_multiparam_count"
      JSON_VALIDATED_ENV_KEY = "discourse.param_limits.json_validated"

      def parse_formatted_parameters(parsers)
        parsed = super
        if content_mime_type&.symbol == :json && parsed.is_a?(Hash)
          count =
            Discourse::ParameterLimits.validate!(
              parsed,
              budget: Discourse::ParameterLimits.budget_for(self),
            )
          set_header(REQUEST_MULTIPARAM_ENV_KEY, count)
          set_header(JSON_VALIDATED_ENV_KEY, true)
        end
        parsed
      rescue Discourse::ParameterLimits::Exceeded
        raise ActionDispatch::Http::Parameters::ParseError,
              "Error occurred while parsing request parameters"
      end

      def GET
        parsed = super
        validate_parameter_source!(
          parsed,
          validated_key: QUERY_VALIDATED_ENV_KEY,
          count_key: QUERY_MULTIPARAM_ENV_KEY,
        )
        parsed
      rescue Discourse::ParameterLimits::Exceeded => e
        raise ActionController::BadRequest, "Invalid query parameters: #{e.message}"
      end

      def query_parameters
        self.GET
      end

      def POST
        parsed = super
        if delete_header(JSON_VALIDATED_ENV_KEY)
          set_header(REQUEST_VALIDATED_ENV_KEY, parsed.object_id)
        else
          validate_parameter_source!(
            parsed,
            validated_key: REQUEST_VALIDATED_ENV_KEY,
            count_key: REQUEST_MULTIPARAM_ENV_KEY,
          )
        end
        parsed
      rescue Rack::QueryParser::QueryLimitError, Discourse::ParameterLimits::Exceeded => e
        raise ActionController::BadRequest, "Invalid request parameters: #{e.message}"
      end

      def request_parameters
        self.POST
      end

      def parameters
        parsed = super
        query_count = get_header(QUERY_MULTIPARAM_ENV_KEY).to_i
        request_count = get_header(REQUEST_MULTIPARAM_ENV_KEY).to_i
        budget = Discourse::ParameterLimits.budget_for(self)
        if (query_count + request_count) > budget.max_multiparameter_keys
          raise ActionController::BadRequest,
                "Invalid request parameters: Multiparameter key count exceeded"
        end
        parsed
      end

      def params
        parameters
      end

      private

      def validate_parameter_source!(parsed, validated_key:, count_key:)
        return if get_header(validated_key) == parsed.object_id

        count =
          Discourse::ParameterLimits.validate!(
            parsed,
            budget: Discourse::ParameterLimits.budget_for(self),
          )
        set_header(count_key, count)
        set_header(validated_key, parsed.object_id)
      end
    end
  end
end
