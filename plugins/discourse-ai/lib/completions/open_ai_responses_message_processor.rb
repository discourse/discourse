# frozen_string_literal: true
module DiscourseAi::Completions
  class OpenAiResponsesMessageProcessor
    PROVIDER_KEY = :open_ai_responses

    attr_reader :prompt_tokens,
                :completion_tokens,
                :cache_read_tokens,
                :cache_write_tokens,
                :stop_reason,
                :reasoning_tokens

    def initialize(partial_tool_calls: false, output_thinking: false)
      @tool = nil # currently streaming ToolCall
      @tool_arguments = +""
      @prompt_tokens = nil
      @completion_tokens = nil
      @cache_read_tokens = nil
      @cache_write_tokens = nil
      @partial_tool_calls = partial_tool_calls
      @streaming_parser = nil # JsonStreamingTracker, if used
      @has_new_data = false
      @output_thinking = output_thinking
      @reasoning_contexts = {}
      @pending_reasonings = []
      @has_first_summary_part = false
      @response_output_items = []
      @message_phases_by_id = {}
      @message_phases_by_index = {}
      @current_message_phase = nil
      @streamed_tools = {}
      @emitted_response_output_items = false
    end

    def incomplete?
      %w[incomplete failed].include?(@status)
    end

    def output_limit_reached
      %w[max_output_tokens max_messages].include?(@stop_reason)
    end

    # @param json [Hash] full JSON response from responses.create / retrieve
    # @return [Array<String,ToolCall,Thinking>] pieces in the order they were produced
    def process_message(json)
      json = normalize_provider_payload(json)
      response = json[:response] || json
      result = []
      pending_reasonings = []

      @emitted_response_output_items = false
      update_stop_reason(response)
      @response_output_items = response[:output] || []
      calls = completed_tool_calls

      @response_output_items.each do |item|
        case item[:type]
        when "reasoning"
          if @output_thinking
            thinking = build_thinking_from_reasoning(item)
            pending_reasonings << thinking
            result << thinking
          end
        when "function_call"
          pending_reasonings.clear
          call = calls.delete(item[:call_id])
          result << call if call
        when "web_search_call"
          if @output_thinking
            result << build_native_tool_thinking(item, include_provider_info: true)
          end
        when "message"
          next if commentary_item?(item)
          text = extract_text(item)
          attach_message_metadata_to_reasonings(pending_reasonings, item)
          result << text if text
        end
      end

      if @output_thinking && (thinking = build_response_output_items_thinking)
        result << thinking
      end

      update_usage(json)
      result
    end

    # @param json [Hash] a single streamed event, already parsed from ND-JSON
    # @return [String, ToolCall, Thinking, Array<ToolCall>, nil] only when a complete chunk is ready
    def process_streamed_message(json)
      json = normalize_provider_payload(json)
      rval = nil
      event_type = json[:type]
      return if @status

      case event_type
      when "response.output_text.delta"
        delta = json[:delta]
        rval = delta if delta && !delta.empty? && message_phase(json) != "commentary"
      when "response.reasoning_summary_part.added"
        rval = build_partial_reasoning_delta(json, prefix: "\n\n") if @has_first_summary_part
      when "response.reasoning_summary_text.delta"
        rval = build_partial_reasoning_delta(json)
      when "response.reasoning_summary_part.done"
        @has_first_summary_part = true
      when "response.output_item.added"
        item = json[:item]
        case item&.dig(:type)
        when "function_call"
          start_tool_stream(item)
        when "message"
          @current_message_phase = item[:phase]
          register_message_phase(json, item)
        when "reasoning"
          @has_first_summary_part = false
          @reasoning_contexts[item[:id]] = +"" if @output_thinking
        end
      when "response.function_call_arguments.delta"
        if @tool && (delta = json[:delta])
          @tool_arguments << delta
          @streaming_parser << delta if @streaming_parser
          rval = current_tool_progress
        end
      when "response.output_item.done"
        item = json[:item]
        return unless item

        case item[:type]
        when "function_call"
          @pending_reasonings.clear
          if @tool && @tool.id == item[:call_id]
            item[:arguments] = @tool_arguments if item[:arguments].blank?
            @streamed_tools[@tool.id] = @tool
          end
          @tool = nil
        when "reasoning"
          rval = finalize_reasoning_context(item) if @output_thinking
        when "web_search_call"
          rval = build_native_tool_thinking(item) if @output_thinking
        when "message"
          phase = message_phase(json, item)
          item[:phase] = phase if phase
          register_message_phase(json, item)
          unless commentary_item?(item)
            attach_message_metadata_to_reasonings(@pending_reasonings, item)
          end
          @current_message_phase = nil
        end
        @response_output_items << item
      when "error"
        @status = @stop_reason = "failed"
      when "response.completed", "response.incomplete", "response.failed"
        response = json[:response] || json
        update_stop_reason(response, event_type: event_type)
        if @status == "completed"
          track_completed_response(response)
          rval = completed_tool_calls.values.presence
        end
      end

      update_usage(json)
      rval
    end

    # Called by JsonStreamingTracker when partial JSON arguments are parsed
    def notify_progress(key, value)
      if @tool
        @tool.partial = true
        @tool.parameters[key.to_sym] = value
        @has_new_data = true
      end
    end

    def current_tool_progress
      if @has_new_data
        @has_new_data = false
        @tool
      end
    end

    def finish
      unless @status
        @status = "failed"
        @stop_reason = "unexpected_eof"
      end
      return [] if incomplete? || @tool || !@output_thinking
      [build_response_output_items_thinking].compact
    end

    private

    def register_message_phase(event, item)
      @message_phases_by_id[item[:id]] = item[:phase] if item[:id]
      @message_phases_by_index[event[:output_index]] = item[:phase] if event[:output_index]
    end

    def message_phase(event, item = nil)
      id = item&.dig(:id) || event[:item_id]
      index = event[:output_index]
      phase = item&.dig(:phase) || event[:phase]
      return phase if phase
      return @message_phases_by_id[id] if @message_phases_by_id.key?(id)
      return @message_phases_by_index[index] if @message_phases_by_index.key?(index)
      @current_message_phase
    end

    def commentary_item?(item)
      item[:type] == "message" && item[:phase] == "commentary"
    end

    def final_message_item?(item)
      item[:type] == "message" && item[:phase] != "commentary"
    end

    def extract_text(message_item)
      (message_item[:content] || [])
        .filter { |content| content[:type] == "output_text" }
        .map { |content| content[:text] }
        .join
    end

    def build_thinking_from_reasoning(item, summary: nil)
      provider_payload = {
        reasoning_id: item[:id],
        encrypted_content: item[:encrypted_content],
      }.compact

      summary ||= (item[:summary] || []).map { |part| part[:text].to_s }.join("\n\n")
      Thinking.new(
        message: summary,
        partial: false,
        provider_info: {
          PROVIDER_KEY => provider_payload,
        },
      )
    end

    # Wait for the terminal response before executing calls: it contains the
    # definitive item order and can add sources to previously streamed searches.
    def completed_tool_calls
      return {} if incomplete? || !contains_function_call?
      has_reasoning = @response_output_items.any? { |item| item[:type] == "reasoning" }
      preceding = []
      calls = {}
      @response_output_items.each do |item|
        if item[:type] == "function_call"
          if item[:status].blank? || item[:status] == "completed"
            id = item[:call_id]
            data = item.slice(:id, :call_id).compact
            # The first call also carries the bot's merged thinking. An empty
            # prefix prevents it from borrowing a later call's reasoning.
            data[:preceding_items] = preceding if preceding.present? ||
              (calls.empty? && has_reasoning)
            tool = @streamed_tools[id] || ToolCall.new(id: id, name: item[:name])
            tool.parameters = ToolArgumentsParser.parse(item[:arguments])
            tool.provider_data = { PROVIDER_KEY => data }
            tool.partial = false
            calls[id] = tool
          end
          preceding = []
        elsif item[:type] == "reasoning" || native_tool_item?(item) || commentary_item?(item)
          preceding << item
        end
      end
      calls
    end

    def build_native_tool_thinking(item, include_provider_info: false)
      provider_info =
        if include_provider_info && !@emitted_response_output_items && replayable_output_items?
          @emitted_response_output_items = true
          response_output_items_provider_info
        else
          {}
        end

      Thinking.new(message: native_tool_summary(item), partial: false, provider_info: provider_info)
    end

    def normalize_provider_payload(payload)
      payload.respond_to?(:deep_symbolize_keys) ? payload.deep_symbolize_keys : payload
    end

    def build_response_output_items_thinking
      return if @emitted_response_output_items || !replayable_output_items?

      @emitted_response_output_items = true
      Thinking.new(message: nil, partial: false, provider_info: response_output_items_provider_info)
    end

    def replayable_output_items?
      return false if incomplete? || @response_output_items.blank? || contains_function_call?
      return true if @response_output_items.any? { |item| native_tool_item?(item) }

      @response_output_items.any? { |item| commentary_item?(item) } &&
        @response_output_items.any? { |item| final_message_item?(item) }
    end

    def response_output_items_provider_info
      { PROVIDER_KEY => { output_items: @response_output_items } }
    end

    def track_completed_response(response)
      output = response[:output]
      return if output.blank?
      output.each_with_index do |item, index|
        next unless item[:type] == "message" && item[:phase].blank?
        phase = @message_phases_by_id[item[:id]] || @message_phases_by_index[index]
        item[:phase] = phase if phase
      end
      @response_output_items = output
    end

    def contains_function_call?
      @response_output_items.any? { |item| item[:type] == "function_call" }
    end

    def native_tool_item?(item)
      item[:type] == "web_search_call"
    end

    def native_tool_summary(item)
      action = item[:action] || {}

      case action[:type]
      when "search"
        queries = Array(action[:queries]).presence || Array(action[:query])
        queries.present? ? "Web search: #{queries.join(", ")}" : "Web search"
      when "open_page"
        target = action.values_at(:url, :page_url, :title).compact.first
        target.present? ? "Web fetch: #{target}" : "Web fetch"
      when "find_in_page"
        target = action.values_at(:pattern, :query).compact.first
        target.present? ? "Web page search: #{target}" : "Web page search"
      else
        "Used native web tool"
      end
    end

    def start_tool_stream(item)
      @tool_arguments = item[:arguments].to_s.dup
      @tool = ToolCall.new(id: item[:call_id], name: item[:name])
      @streaming_parser = JsonStreamingTracker.new(self) if @partial_tool_calls
      @has_new_data = false
    end

    def update_stop_reason(response, event_type: nil)
      @status = response[:status] || event_type&.delete_prefix("response.")
      @stop_reason =
        if @status == "incomplete"
          response.dig(:incomplete_details, :reason).presence || "incomplete"
        else
          @status
        end
    end

    def update_usage(json)
      usage = json.dig(:response, :usage) || json[:usage]
      return if !usage

      @reasoning_tokens = usage.dig(:output_tokens_details, :reasoning_tokens) if usage[
        :output_tokens_details
      ]&.key?(:reasoning_tokens)
      token_details = usage[:input_tokens_details] || {}
      cached_tokens = token_details[:cached_tokens].to_i
      cache_write_tokens = token_details[:cache_write_tokens].to_i

      @prompt_tokens = usage[:input_tokens] - cached_tokens - cache_write_tokens
      @completion_tokens = usage[:output_tokens]
      @cache_read_tokens = cached_tokens
      @cache_write_tokens = cache_write_tokens
    end

    def build_partial_reasoning_delta(json, prefix: nil)
      return unless @output_thinking

      delta = json[:delta]
      delta = prefix + delta.to_s if prefix
      @reasoning_contexts[json[:item_id]]&.concat(delta.to_s)
      Thinking.new(message: delta, partial: true)
    end

    def finalize_reasoning_context(item)
      summary = @reasoning_contexts.delete(item[:id]).presence
      thinking = build_thinking_from_reasoning(item, summary: summary)
      @pending_reasonings << thinking
      thinking
    end

    def attach_message_metadata_to_reasonings(queue, item)
      return if queue.empty?
      return if item[:id].blank? && item[:phase].blank?

      queue.each { |thinking| assign_message_metadata(thinking, item) }
      queue.clear
    end

    def assign_message_metadata(thinking, item)
      data = thinking.provider_info[PROVIDER_KEY] ||= {}
      data[:next_message_id] = item[:id] if item[:id].present?
      data[:next_message_phase] = item[:phase] if item[:phase].present?
    end
  end
end
