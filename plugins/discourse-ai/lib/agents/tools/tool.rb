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

          def custom_system_message
            nil
          end

          # custom tools build their message from the reply's context
          def system_message_for(_context)
            custom_system_message
          end

          # Discovery loads the signature and system message on demand unless this is true.
          # Return true when its system message says when to use the tool. An agent that calls a
          # tool on many replies lists it in Agent#upfront_tools instead.
          # inject_prompt always runs upfront, so put context the model needs to pick a tool there.
          def upfront?
            false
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

          # Approvals carry the tool's parameters, so admin-only tools keep them from moderators.
          def reviewable_by_moderator?
            true
          end

          # Parameter names redacted in approval views and scrubbed once the approval resolves.
          def redacted_approval_parameters
            []
          end

          def redact_approval_parameter(key, value)
            return value if value.blank?
            return "[FILTERED]" if redacted_approval_parameters.map(&:to_s).include?(key.to_s)

            value
          end

          # Tools that can take minutes, so conversations can tell the user it is still working.
          def long_running?
            false
          end

          def available_for_context?(_context)
            true
          end

          # false when a site-wide switch turns the tool off for every conversation
          def available_on_site?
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

        def summary
          I18n.t("discourse_ai.ai_bot.tool_summary.#{translation_key}")
        end

        def details
          I18n.t("discourse_ai.ai_bot.tool_description.#{translation_key}", description_args)
        end

        def dispose
        end

        def approval_title
          summary
        end

        # Replacement heading once the action ran, for tools whose target is
        # renamed by the action itself. nil keeps the pending title.
        def approval_resolved_title
          nil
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

        def redacted_parameters
          redacted = self.class.redacted_approval_parameters
          return parameters if redacted.blank? || !parameters.is_a?(Hash)

          parameters.each_with_object({}) do |(key, value), result|
            result[key] = self.class.redact_approval_parameter(key, value)
          end
        end

        def approval_parameters
          parameters.filter_map do |key, value|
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
            guardian.can_see_topic?(target)
          when Post
            target.topic.present? && guardian.can_see_post?(target)
          when Category
            guardian.can_see_category?(target)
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
          body: nil,
          max_body_bytes: nil,
          timeout: nil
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
            max_body_bytes: max_body_bytes,
            read_timeout: timeout,
            total_timeout: timeout,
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
