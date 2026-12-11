# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class SiteAdministrationWriteTool < RequesterOwnedWriteTool
        def self.mandatory_approval?
          true
        end

        def validation_error
          guardian = requester_guardian!
          guardian.ensure_is_admin!
          schema_arguments!
          super
        rescue RequesterConversationRequired
          private_write_error
        rescue Discourse::InvalidAccess
          error_response(I18n.t("invalid_access"))
        rescue Discourse::InvalidParameters
          error_response(I18n.t("discourse_ai.ai_bot.site_administration.invalid_arguments"))
        end

        private

        def administer_site
          guardian = requester_guardian!
          guardian.ensure_is_admin!
          yield guardian, schema_arguments!
        rescue RequesterConversationRequired
          private_write_error
        rescue Discourse::InvalidAccess
          error_response(I18n.t("invalid_access"))
        rescue Discourse::InvalidParameters
          error_response(I18n.t("discourse_ai.ai_bot.site_administration.invalid_arguments"))
        end
      end
    end
  end
end
