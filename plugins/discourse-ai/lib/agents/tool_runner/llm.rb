# frozen_string_literal: true

module DiscourseAi
  module Agents
    class ToolRunner
      module Llm
        # About 250k tokens, which takes the slowest tokenizer about a second.
        MAX_TRUNCATE_INPUT_CHARS = 1_000_000

        def attach_truncate(host_functions)
          host_functions.attach(
            "_llm_truncate",
            ->(text, length) do
              text = text.to_s
              if text.length > MAX_TRUNCATE_INPUT_CHARS
                raise QuickRacer::ScriptError,
                      "llm.truncate accepts at most #{MAX_TRUNCATE_INPUT_CHARS} characters"
              end
              @llm.tokenizer.truncate(text, length, strict: SiteSetting.ai_strict_token_counting)
            end,
            max_calls: 500,
          )

          host_functions.attach(
            "_llm_generate",
            ->(prompt, options) do
              in_attached_function do
                options ||= {}
                response_format = options["response_format"]

                response_format = { "type" => "json_object" } if options["json"]

                if response_format && !response_format.is_a?(Hash)
                  raise QuickRacer::ScriptError.new("response_format must be a hash")
                end
                response =
                  @llm.generate(
                    convert_js_prompt_to_ruby(prompt),
                    user: llm_user,
                    feature_name: "custom_tool_#{tool.name}",
                    execution_context: @context.execution_context,
                    cancel_manager: @context.cancel_manager,
                    response_format: response_format,
                    temperature: options["temperature"],
                    top_p: options["top_p"],
                    max_tokens: options["max_tokens"],
                    max_response_tokens: options["max_response_tokens"],
                    thinking_effort: options["thinking_effort"],
                    stop_sequences: options["stop_sequences"],
                  )
                DiscourseAi::Completions::Llm.text_from_response(response)
              end
            end,
          )
        end

        private

        def convert_js_prompt_to_ruby(prompt)
          if prompt.is_a?(String)
            prompt
          elsif prompt.is_a?(Hash)
            messages = prompt["messages"]
            if messages.blank? || !messages.is_a?(Array)
              raise QuickRacer::ScriptError.new("Prompt must have messages")
            end
            messages.each(&:symbolize_keys!)
            messages.each { |message| message[:type] = message[:type].to_sym }
            DiscourseAi::Completions::Prompt.new(messages: prompt["messages"])
          else
            raise QuickRacer::ScriptError.new("Prompt must be a string or a hash")
          end
        end

        def llm_user
          @llm_user ||= post&.user || @bot_user
        end

        def post
          return @post if defined?(@post)
          post_id = @context.post_id
          @post = post_id && Post.find_by(id: post_id)
        end
      end
    end
  end
end
