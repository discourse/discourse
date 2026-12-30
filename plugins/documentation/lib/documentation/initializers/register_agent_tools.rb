# frozen_string_literal: true

module ::Documentation
  module Initializers
    class RegisterAgentTools < Initializer
      def apply
        return if !defined?(DiscourseAi)

        DiscourseAi.register_tools(
          [
            Documentation::AgentTools::ReadDocumentationIndex,
            Documentation::AgentTools::ListUnindexedDocumentationTopics,
            Documentation::AgentTools::EditDocumentationIndex,
          ],
          plugin:,
        )
      end
    end
  end
end
