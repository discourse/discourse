# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class ListAuthoringGuides < RepositoryReadTool
        def self.name
          "discourse_list_authoring_guides"
        end

        def self.translation_key
          "list_authoring_guides"
        end

        def self.signature
          signature_with_schema(
            description: "List the installed guides for authoring Discourse site code.",
            parameters: [],
          )
        end

        def invoke
          @result_if_truncated = nil
          bounded_read_result(
            AuthoringGuides.list(guardian: repository_guardian),
            retry_message: I18n.t("discourse_ai.ai_bot.forum_read.guide_catalog_too_large"),
          )
        rescue Discourse::InvalidAccess
          repository_read_failure
        end
      end
    end
  end
end
