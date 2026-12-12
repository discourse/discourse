# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class ListUserAccounts < RequesterOwnedReadTool
        def self.name
          "discourse_list_user_accounts"
        end

        def self.translation_key
          "list_user_accounts"
        end

        def self.signature
          schema = DiscourseMcp::Tools::ListUsers::INPUT_SCHEMA
          signature_from_schema(
            description:
              "List Discourse accounts visible to staff. Filter by username or account status.",
            input_schema:
              schema.merge(properties: schema.fetch(:properties).except(:include_emails)),
          )
        end

        def invoke
          guardian = requester_guardian!
          args = schema_arguments!
          page = args.fetch("page", 0)
          limit = args.fetch("limit", 100)
          result =
            AdminUserIndexQuery.page_for_staff(
              guardian:,
              params: {
                query: args.fetch("query", "active"),
                filter: args["filter"],
                filter_username_only: true,
                order: args["order"],
                asc: args.fetch("ascending", false),
              },
              page:,
              limit:,
            )
          rows =
            result.users.map do |user|
              {
                id: user.id,
                username: user.username,
                active: user.active?,
                approved: user.approved?,
                admin: user.admin?,
                moderator: user.moderator?,
                suspended: user.suspended?,
                silenced: user.silenced?,
                staged: user.staged?,
              }
            end
          bounded_read_result(
            {
              users: rows,
              meta: {
                page:,
                limit:,
                returned: rows.length,
                has_more: result.has_more,
                next_page: (page + 1 if result.has_more),
              },
            },
            retry_message: I18n.t("discourse_ai.ai_bot.community_tools.result_too_large"),
          )
        rescue Discourse::InvalidAccess
          error_response(I18n.t("invalid_access"))
        rescue Discourse::InvalidParameters
          error_response(I18n.t("discourse_ai.ai_bot.community_tools.invalid_user_arguments"))
        end
      end
    end
  end
end
