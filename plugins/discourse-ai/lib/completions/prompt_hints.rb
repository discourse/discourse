# frozen_string_literal: true

module DiscourseAi
  module Completions
    module PromptHints
      TOKEN_BUDGET_FINAL_ANSWER_HINT = <<~TEXT.strip
        [The turn work allowance has been reached — no further tool calls are available.]
        Answer directly from what you have; do not spend tokens deliberating at length.
        Provide your final response now using the information already gathered.
        Do not describe additional tool calls or future work as though you will perform them.
        If the task is not fully complete, clearly state what was accomplished
        and what still needs to be done so the user can continue in a follow-up message.
      TEXT
      TOOL_INVOCATION_BUDGET_FINAL_ANSWER_HINT = <<~TEXT.strip
        [The tool invocation limit has been reached — no further tool calls are available.]
        Answer directly from what you have; do not spend tokens deliberating at length.
        Provide your final response now using the information already gathered.
        If the evidence is insufficient, say so instead of attempting another tool call.
      TEXT
      COMPLETION_LIMIT_FINAL_ANSWER_HINT = <<~TEXT.strip
        [The shared completion safety limit has been reached — no further tool calls are available.]
        Answer directly from what you have; do not spend tokens deliberating at length.
        Provide one final response using the information already gathered.
      TEXT
      MCP_FAILURE_FINAL_ANSWER_HINT = <<~TEXT.strip
        [Repeated MCP tool failures have stopped further tool calls for this turn.]
        Provide a concise final answer explaining the actual error and what remains undone.
        Do not claim success without successful tool evidence. Do not repeat or promise more calls.
      TEXT
      LEGACY_BUDGET_EXHAUSTED_HINT = <<~TEXT.strip
        [Turn budget exhausted — you cannot call any more tools.]
        Answer directly from what you have; do not spend tokens deliberating at length.
        Provide your final response using the information already gathered.
        If the task is not fully complete, clearly state what was accomplished
        and what still needs to be done so the user can continue in a follow-up message.
      TEXT
      BUDGET_EXHAUSTED_HINT = TOKEN_BUDGET_FINAL_ANSWER_HINT
      # Older saved prompts may still contain this hint.
      TOOL_DISCOVERY_RETRY_HINT =
        "A tool you requested is not loaded for this reply. Call tool_discovery with its exact name before using it."
      TOOL_DISCOVERY_LOADED_RETRY_HINT =
        "The tools you requested may now be available. Check your tool list and repeat the calls you still need. Use tool_discovery for other tools."
      TOOL_DISCOVERY_CORRECTION_HINT = <<~TEXT.strip
        A tool you requested is unavailable. Use a tool already in your tool list, or call tool_discovery with a short description of what you need.
        If you have enough information, answer directly.
      TEXT
      TOOL_DISCOVERY_FINAL_ANSWER_HINT = <<~TEXT.strip
        [Tool discovery could not complete the requested tool call. No further tool calls are available.]
        Provide a final answer using the information you have. Say what you could not complete.
      TEXT
      TRANSIENT_HINTS = [
        TOKEN_BUDGET_FINAL_ANSWER_HINT,
        TOOL_INVOCATION_BUDGET_FINAL_ANSWER_HINT,
        COMPLETION_LIMIT_FINAL_ANSWER_HINT,
        MCP_FAILURE_FINAL_ANSWER_HINT,
        LEGACY_BUDGET_EXHAUSTED_HINT,
        TOOL_DISCOVERY_RETRY_HINT,
        TOOL_DISCOVERY_LOADED_RETRY_HINT,
        TOOL_DISCOVERY_CORRECTION_HINT,
        TOOL_DISCOVERY_FINAL_ANSWER_HINT,
      ].freeze

      # Older saved prompts have only the hint text. An attributed user can quote it verbatim.
      def self.transient_hint?(message)
        message[:type] == :user && message[:id].blank? && message[:name].blank? &&
          TRANSIENT_HINTS.include?(message[:content])
      end
    end
  end
end
