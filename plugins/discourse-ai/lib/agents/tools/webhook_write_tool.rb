# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class WebhookWriteTool < SiteAdministrationWriteTool
        private

        def administer_webhook
          administer_site do |guardian, args|
            ensure_public_destination!(args["payload_url"]) if args.key?("payload_url")
            yield guardian, args
          end
        rescue WebHookAdministration::Failure => error
          error_response(I18n.t("mcp.errors.#{error.code}", **error.details))
        rescue ActiveRecord::RecordInvalid
          error_response(I18n.t("discourse_ai.ai_bot.site_administration.invalid_webhook"))
        end

        def ensure_public_destination!(value)
          uri = URI.parse(value.strip)
          if uri.query.present? || uri.userinfo.present?
            raise WebHookAdministration::Failure.new(:webhook_invalid_destination)
          end
        rescue URI::Error
          raise WebHookAdministration::Failure.new(:webhook_invalid_destination)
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
