# frozen_string_literal: true

module DiscourseAi
  module Completions
    module Endpoints
      class OpenAiResponses < Base
        include OpenAiShared

        def self.can_contact?(llm_model)
          %w[open_ai azure].include?(llm_model.provider) &&
            llm_model.url.to_s.include?("/v1/responses")
        end

        def incomplete_reason
          return unless processor.incomplete?

          processor.stop_reason == "max_output_tokens" ? :truncated : :incomplete
        end

        private

        def srv_fallback_path
          "/v1/responses"
        end

        def prepare_payload(prompt, model_params, dialect)
          payload = default_options.merge(model_params).merge(messages: prompt)

          reasoning_payload = { summary: "auto" }
          reasoning_payload[:effort] = reasoning_effort if reasoning_effort
          reasoning_payload[:mode] = reasoning_mode if reasoning_mode
          payload.merge!(reasoning: reasoning_payload)
          payload[:service_tier] = service_tier if service_tier

          if @streaming_mode
            payload[:stream] = true
            payload[:stream_options] = { include_usage: true } if llm_model.provider == "open_ai"
          end

          if !xml_tools_enabled?
            if dialect.tools.present?
              payload[:tools] = dialect.tools
              if dialect.tool_choice.present?
                if dialect.tool_choice == :none
                  payload[:tool_choice] = "none"
                else
                  payload[:tool_choice] = { type: "function", name: dialect.tool_choice }
                end
              end
            end
          end

          native_tools = dialect.native_tools
          payload[:tools] = (payload[:tools] || []).concat(native_tools) if native_tools.present?

          convert_payload_to_responses_api!(payload)
          payload[:include] ||= []
          payload[:include] << "reasoning.encrypted_content"
          if native_tools.any? { |tool| tool[:type] == "web_search" }
            payload[:include] << "web_search_call.action.sources"
          end

          payload
        end

        def convert_payload_to_responses_api!(payload)
          payload[:input] = payload.delete(:messages)
          completion_tokens = payload.delete(:max_completion_tokens) || payload.delete(:max_tokens)
          payload[:max_output_tokens] = completion_tokens if completion_tokens

          if payload[:response_format]
            format = payload.delete(:response_format)
            if format && format[:json_schema]
              payload[:text] ||= {}
              payload[:text][:format] = format[:json_schema]
              payload[:text][:format][:type] ||= "json_schema"
            end
          end

          payload.delete(:stream_options)
        end

        def processor
          @processor ||=
            OpenAiResponsesMessageProcessor.new(
              partial_tool_calls: partial_tool_calls,
              output_thinking: output_thinking,
            )
        end
      end
    end
  end
end
