# frozen_string_literal: true

module DiscourseWorkflows
  class SandboxBudget
    # About one second of JavaScript, or ten evaluations that each use all of `JsSandbox::FUEL`.
    TOTAL_FUEL = 25_000_000_000
    FUEL_KEY = "__sandbox_fuel_used"
    ELAPSED_KEY = "__sandbox_elapsed_ms"
    CONTEXT_KEYS = [FUEL_KEY, ELAPSED_KEY].freeze

    def initialize(context = nil, fuel: TOTAL_FUEL)
      @context = context || {}
      @fuel = fuel
    end

    def charge!(fuel:, elapsed_ms:)
      @context[ELAPSED_KEY] = (current_elapsed_ms + elapsed_ms).round(3)
      total = fuel_used + fuel
      @context[FUEL_KEY] = total

      return if total <= @fuel

      raise JsSandbox::BudgetExceededError, exceeded_message
    end

    def exceeded_message
      "The JavaScript in this workflow run did more work than allowed " \
        "(#{@fuel.to_formatted_s(:delimited)} fuel, about one second of computing). " \
        "Simplify the Code nodes and expressions, or process fewer items per run."
    end

    def fuel_used
      @context.fetch(FUEL_KEY, 0).to_i
    end

    def current_elapsed_ms
      @context.fetch(ELAPSED_KEY, 0).to_f
    end
  end
end
