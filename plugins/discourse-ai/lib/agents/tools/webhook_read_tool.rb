# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class WebhookReadTool < SiteAdministrationReadTool
        private

        def read_webhooks(&block)
          read_as_admin(&block)
        rescue WebHookAdministration::Failure => error
          error_response(I18n.t("mcp.errors.#{error.code}", **error.details))
        end

        def webhook_json(hook)
          WebHookSummarySerializer.new(hook, root: false).as_json
        end
      end
    end
  end
end
