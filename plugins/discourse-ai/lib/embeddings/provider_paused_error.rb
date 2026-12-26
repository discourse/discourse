# frozen_string_literal: true

module DiscourseAi
  module Embeddings
    class ProviderPausedError < StandardError
      def initialize
        super("Embedding provider is temporarily paused")
      end
    end
  end
end
