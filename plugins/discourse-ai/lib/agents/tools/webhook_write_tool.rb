# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class WebhookWriteTool < SiteAdministrationWriteTool
        def validation_error
          error = super
          return error if error

          validate_destination!(schema_arguments!)
          nil
        rescue WebHookAdministration::Failure => error
          error_response(I18n.t("mcp.errors.#{error.code}", **error.details))
        end

        private

        def administer_webhook
          administer_site do |guardian, args|
            validate_destination!(args)
            yield guardian, args
          end
        rescue WebHookAdministration::Failure => error
          error_response(I18n.t("mcp.errors.#{error.code}", **error.details))
        rescue ActiveRecord::RecordInvalid
          error_response(I18n.t("discourse_ai.ai_bot.site_administration.invalid_webhook"))
        end

        def validate_destination!(args)
          if args.key?("payload_url")
            WebHookAdministration.validate_destination!(args["payload_url"], allow_query: false)
          end
        end

        def webhook_values(args)
          args.slice(*WebHookAdministration::CONFIGURATION_FIELDS).except("secret")
        end

        def webhook_json(hook)
          WebHookSummarySerializer.new(hook, root: false).as_json
        end
      end
    end
  end
end
