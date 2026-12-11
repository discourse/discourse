# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class GetSetupGuide < ForumReadTool
        def self.name
          "discourse_get_setup_guide"
        end

        def self.translation_key
          "get_setup_guide"
        end

        def self.accepted_options
          super +
            [
              option(:include_themes, type: :boolean),
              option(:include_categories, type: :boolean),
              option(:include_topics, type: :boolean),
            ]
        end

        def self.signature
          signature_with_schema(
            description:
              "Get the Discourse setup guide and configured parts of the current site snapshot.",
            parameters: [],
          )
        end

        def invoke
          @result_if_truncated = nil
          result =
            SiteSetupGuide.read(
              guardian: read_guardian(require_private_conversation: true),
              include_themes: options[:include_themes] == true,
              include_categories: options[:include_categories] == true,
              include_topics: options[:include_topics] == true,
            )
          result[:site][:tools] = Array(context.runtime_tools).map do |tool|
            tool.signature.fetch(:name)
          end
          bounded_read_result(
            result,
            retry_message: I18n.t("discourse_ai.ai_bot.forum_read.setup_guide_too_large"),
          )
        rescue Discourse::InvalidAccess
          error_response(I18n.t("discourse_ai.ai_bot.forum_read.repository_access_required"))
        end
      end
    end
  end
end
