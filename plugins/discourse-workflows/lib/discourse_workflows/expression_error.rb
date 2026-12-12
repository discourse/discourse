# frozen_string_literal: true

module DiscourseWorkflows
  class ExpressionError < StandardError
    attr_reader :expression, :reason, :type

    def self.caused?(error)
      error.is_a?(self) || error&.cause.is_a?(self)
    end

    def initialize(expression:, reason:, type:)
      @expression = expression
      @reason = reason
      @type = type
      super("#{expression}: #{reason}")
    end
  end
end
