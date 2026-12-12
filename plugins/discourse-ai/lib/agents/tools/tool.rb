# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class Tool
        # Why 30 mega bytes?
        # This general limit is mainly a security feature to avoid tools
        # forcing infinite downloads or causing memory exhaustion.
        # The limit is somewhat arbitrary and can be increased in future if needed.
        MAX_RESPONSE_BODY_LENGTH = 30.megabytes

        class << self
          def signature
            raise NotImplemented
          end

          def signature_with_schema(description:, parameters:)
            definition = { name:, description:, parameters: }
            schema = Completions::ToolDefinition.from_hash(definition).parameters_json_schema
            definition.merge(json_schema: schema.merge(additionalProperties: false))
          end

          def signature_from_schema(description:, input_schema:)
            schema = input_schema.deep_stringify_keys
            properties = schema.fetch("properties", {})
            required = schema.fetch("required", [])
            parameters =
              properties.map do |parameter_name, property|
                {
                  name: parameter_name,
                  description: property["description"],
                  type: Array(property["type"]).compact.first || "object",
                  required: required.include?(parameter_name),
                }.compact
              end
            { name:, description:, parameters:, json_schema: schema }
          end

          def argument_schema
            signature.fetch(:json_schema)
          end

          def name
            raise NotImplemented
          end

          def custom?
            false
          end

          def accepted_options
            []
          end

          def option(name, type:, values: nil, default: nil)
            DiscourseAi::Agents::Tools::Option.new(
              tool: self,
              name: name,
              type: type,
              values: values,
              default: default,
            )
          end

          def help
            I18n.t("discourse_ai.ai_bot.tool_help.#{translation_key || signature[:name]}")
          end

          def translation_key
            nil
          end

          def legacy_names
            []
          end

          def custom_system_message
            nil
          end

          def allow_partial_tool_calls?
            false
          end

          def requires_approval?
            false
          end

          def mandatory_approval?
            false
          end

          # Tools that can take minutes, so conversations can tell the user it is still working.
          def long_running?
            false
          end

          def available_for_context?(_context)
            true
          end

          # unused: approval replay always sets the approver as context.user
          # for guardian checks (ReviewableAiToolAction#perform_approve)
          def attribute_to_approver?
            false
          end

          def inject_prompt(prompt:, context:, agent:)
          end

          def available_custom_image_tools
            image_tool_ids = AiTool.where(enabled: true, is_image_generation_tool: true).pluck(:id)
            image_tool_ids.map do |tool_id|
              DiscourseAi::Agents::Tools::Custom.class_instance(tool_id)
            end
          end
        end

        # llm being public makes it a bit easier to test
        attr_accessor :custom_raw, :parameters, :llm, :provider_data
        attr_reader :tool_call_id, :agent_options, :bot_user, :context, :agent

        def initialize(
          parameters,
          tool_call_id: "",
          agent_options: {},
          bot_user:,
          llm:,
          context: nil,
          provider_data: {},
          agent: nil
        )
          @parameters = parameters
          @tool_call_id = tool_call_id
          @agent_options =
            agent_options.is_a?(Hash) ? agent_options.with_indifferent_access : agent_options
          @bot_user = bot_user
          @llm = llm
          @context = context.nil? ? DiscourseAi::Agents::BotContext.new(messages: []) : context
          @provider_data = provider_data.is_a?(Hash) ? provider_data.deep_symbolize_keys : {}
          @agent = agent
          if !@context.is_a?(DiscourseAi::Agents::BotContext)
            raise ArgumentError, "context must be a DiscourseAi::Agents::Context"
          end
        end

        def name
          self.class.name
        end

        def mandatory_approval?
          self.class.mandatory_approval?
        end

        def summary
          I18n.t("discourse_ai.ai_bot.tool_summary.#{translation_key}")
        end

        def details
          I18n.t("discourse_ai.ai_bot.tool_description.#{translation_key}", description_args)
        end

        def approval_title
          summary
        end

        # Replacement heading once the action ran, for tools whose target is
        # renamed by the action itself. nil keeps the pending title.
        def approval_resolved_title
          nil
        end

        def execute_approval_in_background?
          false
        end

        def approval_changes
          []
        end

        def approval_show_description?
          true
        end

        def approval_description_label
          nil
        end

        def approval_details
          details
        end

        # Used instead of approval_details when they are longer than an approval
        # surface allows, such as a chat message. Tools with large details can
        # override this with a compact version of the same action.
        def compact_approval_details(max_length:)
          notice = I18n.t("discourse_ai.ai_bot.chat_tool_approval.details_shortened")
          available = max_length - notice.length - 2
          return notice.truncate(max_length) if available <= 0

          "#{notice}\n\n#{approval_details.to_s.truncate(available)}"
        end

        def approval_question
          I18n.t("discourse_ai.ai_bot.chat_tool_approval.question")
        end

        def parameters_for_approval
          parameters
        end

        def parameters_for_history
          parameters
        end

        def approval_parameters(arguments = parameters)
          public_parameters = AiToolAction.public_parameters(arguments)
          public_parameters.filter_map do |key, value|
            next if key.to_s == "reason"

            parameter = {
              label: key.to_s,
              value: value.is_a?(String) ? value : JSON.generate(value),
            }
            if %w[color text_color].include?(key.to_s) && value.to_s.match?(/\A#?[0-9a-fA-F]{6}\z/)
              parameter[:color] = value.to_s.delete_prefix("#")
            end
            parameter
          end
        end

        # Approval previews are built before the tool's own permission checks
        # run, so they must only describe targets the requesting user can see.
        def previewable?(target)
          case target
          when Topic
            guardian.can_see_topic?(target) &&
              (
                context.channel_id.blank? ||
                  (
                    !target.private_message? && !target.read_restricted_category? &&
                      !target.shared_draft
                  ) || private_conversation_for?(context.user)
              )
          when Post
            topic = target.topic
            return false if !topic || !guardian.can_see_post?(target)
            return true if context.channel_id.blank?
            if !topic.private_message? && !topic.read_restricted_category? && !topic.shared_draft &&
                 !target.whisper?
              return true
            end

            private_conversation_for?(context.user)
          when Category
            guardian.can_see_category?(target) &&
              (
                !target.read_restricted? ||
                  (context.channel_id.blank? && context.topic_id.blank?) ||
                  private_conversation_for?(context.user)
              )
          else
            false
          end
        end

        def help
          I18n.t("discourse_ai.ai_bot.tool_help.#{translation_key}")
        end

        def options
          result = ActiveSupport::HashWithIndifferentAccess.new
          self.class.accepted_options.each do |option|
            val = @agent_options[option.name]
            if val
              case option.type
              when :boolean
                val = (val.to_s == "true")
              when :integer
                val = val.to_i
              when :enum
                val = val.to_s
                val = option.default if option.values && !option.values.include?(val)
              end
              result[option.name] = val
            elsif val.nil?
              result[option.name] = option.default
            end
          end
          result
        end

        def max_invocations
          options[:max_invocations].to_i
        end

        def invocation_limited?
          max_invocations.positive?
        end

        def work_evidence(result)
          result.to_json
        end

        def result_if_truncated
          nil
        end

        def chain_next_response?
          true
        end

        # Validation run before a tool that requires approval is queued (and
        # again at approval-replay time). Return an error response (see
        # #error_response) when the request is invalid, so a malformed or
        # infeasible action (e.g. an unknown username) never creates a review
        # item that could only fail on approval. Return nil when it is valid.
        def validation_error
          nil
        end

        protected

        def fetch_default_branch(repo)
          github_client.get("https://api.github.com/repos/#{repo}")["default_branch"]
        rescue Discourse::GithubApi::Error
          "main"
        end

        def send_http_request(
          url,
          headers: {},
          follow_redirects: false,
          method: :get,
          body: nil,
          &blk
        )
          self.class.send_http_request(
            url,
            headers: headers,
            follow_redirects: follow_redirects,
            method: method,
            body: body,
            &blk
          )
        end

        def github_client
          ::Discourse::GithubApi.for(token: SiteSetting.ai_bot_github_access_token)
        end

        def self.send_http_request(
          url,
          headers: {},
          follow_redirects: false,
          method: :get,
          body: nil
        )
          raise "Expecting caller to use a block" if !block_given?

          uri = nil
          url = UrlHelper.normalized_encode(url)
          uri =
            begin
              URI.parse(url)
            rescue StandardError
              nil
            end

          return if !uri

          if follow_redirects
            fd =
              FinalDestination.new(
                url,
                validate_uri: true,
                max_redirects: 5,
                follow_canonical: true,
                default_user_agent: DiscourseAi::AiBot::USER_AGENT,
              )

            uri = fd.resolve
          elsif !FinalDestination.new(url).validate_uri
            return
          end

          return if uri.blank?

          request = nil
          if method == :get
            request = FinalDestination::HTTP::Get.new(uri)
          elsif method == :post
            request = FinalDestination::HTTP::Post.new(uri)
          elsif method == :put
            request = FinalDestination::HTTP::Put.new(uri)
          elsif method == :patch
            request = FinalDestination::HTTP::Patch.new(uri)
          elsif method == :delete
            request = FinalDestination::HTTP::Delete.new(uri)
          end

          raise ArgumentError, "Invalid method: #{method}" if !request

          request.body = body if body

          request["User-Agent"] = DiscourseAi::AiBot::USER_AGENT
          headers.each { |k, v| request[k] = v }

          FinalDestination::HTTP.start(
            uri.hostname,
            uri.port,
            use_ssl: uri.scheme == "https",
          ) { |http| http.request(request) { |response| yield response, uri } }
        end

        def self.read_response_body(response, max_length: nil)
          max_length ||= MAX_RESPONSE_BODY_LENGTH

          body = +""
          response.read_body do |chunk|
            body << chunk
            break if body.bytesize > max_length
          end

          if body.bytesize > max_length
            body[0...max_length].scrub
          else
            body.scrub
          end
        end

        def read_response_body(response, max_length: nil)
          self.class.read_response_body(response, max_length: max_length)
        end

        def truncate(text, llm:, percent_length: nil, max_length: nil)
          if !percent_length && !max_length
            raise ArgumentError, "You must provide either percent_length or max_length"
          end

          target = llm.max_prompt_tokens
          target = (target * percent_length).to_i if percent_length

          if max_length
            target = max_length if target > max_length
          end

          llm.tokenizer.truncate(text, target, strict: SiteSetting.ai_strict_token_counting)
        end

        def acting_user
          bot_user || Discourse.system_user
        end

        def guardian
          Guardian.new(context.user || acting_user)
        end

        def schema_arguments!(arguments = parameters)
          arguments = arguments.deep_stringify_keys
          schema = self.class.argument_schema
          raise Discourse::InvalidParameters unless JSONSchemer.schema(schema).valid?(arguments)

          arguments
        end

        def private_conversation_for?(user)
          FindCategory.private_conversation?(context, user:)
        end

        def translation_key
          self.class.translation_key || name
        end

        def reason
          parameters[:reason].to_s.strip
        end

        def error_response(message)
          { status: "error", error: message }
        end

        def description_args
          {}
        end

        def format_results(rows, column_names = nil, args: nil)
          rows = rows&.map { |row| yield row } if block_given?

          if !column_names
            index = -1
            column_indexes = {}

            rows =
              rows&.map do |data|
                new_row = []
                data.each do |key, value|
                  found_index = column_indexes[key.to_s] ||= (index += 1)
                  new_row[found_index] = value
                end
                new_row
              end
            column_names = column_indexes.keys
          end

          # this is not the most efficient format
          # however this is needed cause GPT 3.5 / 4 was steered using JSON
          result = { column_names: column_names, rows: rows }
          result[:args] = args if args
          result
        end
      end
    end
  end
end
