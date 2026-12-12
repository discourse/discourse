# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class SearchTagGroups < ForumReadTool
        def self.name
          "discourse_search_tag_groups"
        end

        def self.translation_key
          "search_tag_groups"
        end

        def self.available?
          SiteSetting.tagging_enabled
        end

        def self.signature
          signature_from_schema(
            description: "Search visible tag groups by name or exact group names.",
            input_schema: DiscourseMcp::Tools::SearchTagGroups::INPUT_SCHEMA,
          )
        end

        def invoke
          raise Discourse::InvalidAccess unless self.class.available?

          guardian = read_guardian(require_private_conversation: true)
          args = schema_arguments!
          limit = args.fetch("limit", 100)
          search = TagGroupSearch.search_page(guardian, q: args["q"], names: args["names"], limit:)
          bounded_read_result(
            { results: search.results, limit:, truncated: search.truncated },
            retry_message: I18n.t("discourse_ai.ai_bot.forum_read.reduce_limit"),
          )
        rescue Discourse::InvalidAccess
          error_response(I18n.t("invalid_access"))
        rescue Discourse::InvalidParameters
          error_response(I18n.t("discourse_ai.ai_bot.community_tools.invalid_tag_group_arguments"))
        end
      end
    end
  end
end
