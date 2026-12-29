# frozen_string_literal: true

module DiscourseAi
  module Agents
    # How an administrator connects their own AI app to the site's MCP server,
    # whatever they'll use it for: each app's setup steps, what stops apps
    # from signing in, and which apps are connected. Tools that hand work to
    # an app build on it.
    module McpAppSetup
      # Apps with setup steps, in the order they're offered.
      APPS = %w[claude chatgpt claude_code codex cursor vscode].freeze
<<<<<<< refs/backport/target
=======
      FEATURE = :mcp_apps
      # Apps name themselves, so names are cut short before a model reads them.
      MAX_APP_NAME_LENGTH = 100

      def self.visible?(user)
        denial(user:, phase: :visibility).nil?
      end

      # Returns why the user can't connect their own app here, or nil when
      # they can.
      def self.denial(user:, phase:)
        return I18n.t("discourse_ai.mcp_app_setup.not_allowed") if !user&.admin?

        access = AdminAssistantAccess.check(feature: FEATURE, user:, phase:)
        return if access.allowed

        access.message.presence || I18n.t("discourse_ai.mcp_app_setup.unavailable")
      end

      # Whether only the user reads the replies, so it's safe to show them their
      # own connected apps. Bots are trusted only if this site writes their
      # replies: external bots read conversations with their own API keys.
      def self.private_conversation?(context)
        return false if !context&.user

        visibility_guardian = context.visibility_guardian
        return false if visibility_guardian && visibility_guardian.user != context.user

        member_ids = Tools::FindCategory.conversation_member_ids(context)
        return false if member_ids.nil?

        trusted_ids = [
          context.user.id,
          Discourse::SYSTEM_USER_ID,
          *AiAgent.with_llm_replies.with_user.pluck(:user_id),
          *LlmModel.with_user.pluck(:user_id),
        ]
        (member_ids - trusted_ids).empty?
      end

      # A global setting keeps the server off, so nothing here can turn it on.
      def self.server_blocked?
        !SiteSetting.mcp_server_enabled &&
          SiteSetting.shadowed_settings.include?(:mcp_server_enabled)
      end

      def self.connected?(user)
        ids =
          McpOauthAuthorization.where(
            user:,
            status: %w[active consent_required],
            revoked_at: nil,
          ).pluck(:id)
        ids_with_credentials(ids).any?
      end

      # Approving an app doesn't mean it ever collected a token, e.g. when the
      # redirect back to it failed, so only these can actually connect.
      def self.ids_with_credentials(authorization_ids)
        credential_scopes(authorization_ids).keys.to_set
      end

      # The scope sets of each authorization's live tokens. A refresh can narrow
      # them below what was approved, so these are what an app can really use.
      def self.credential_scopes(authorization_ids)
        return {} if authorization_ids.empty?

        now = Time.zone.now
        access =
          McpOauthAccessToken
            .where(mcp_oauth_authorization_id: authorization_ids, revoked_at: nil)
            .where("expires_at > ?", now)
            .pluck(:mcp_oauth_authorization_id, :scopes)
        refresh =
          McpOauthRefreshToken
            .where(mcp_oauth_authorization_id: authorization_ids, revoked_at: nil, consumed_at: nil)
            .where("expires_at > ?", now)
            .pluck(:mcp_oauth_authorization_id, :scopes)

        (access + refresh).each_with_object({}) do |(id, scopes), by_id|
          (by_id[id] ||= Set.new) << scopes.sort
        end
      end

      # Whether to suggest connecting an app before the user has asked: only
      # to admins who could, and haven't yet.
      def self.suggest_connection?(user)
        visible?(user) && !server_blocked? && !connected?(user)
      end

      # A site owner still setting up their site gets their app pointed at the
      # setup guide, which is where the site's own setup flow sends them too,
      # as long as their app may call it.
      def self.starter_message(user, setup_guide:)
        key = AdminOnboarding.shown_to?(user) && setup_guide ? "site_setup" : "general"

        I18n.t("discourse_ai.mcp_app_setup.starter_messages.#{key}", site_url: Discourse.base_url)
      end
>>>>>>> refs/backport/source

      def self.app_name(app)
        I18n.t("discourse_ai.mcp_app_setup.apps.#{app}.name")
      end

      def self.app_steps(app, site_name:)
        I18n.t(
          "discourse_ai.mcp_app_setup.apps.#{app}.steps",
          url: DiscourseMcp.resource_url,
          name: site_name,
        )
      end

      # What stops apps from signing in, beyond what turning access on fixes.
      def self.sign_in_notes
        case SiteSetting.mcp_oauth_client_id_metadata_policy
        when "approved_domains"
          domains = SiteSetting.mcp_oauth_client_id_metadata_domains.split("|").compact_blank
          [
            I18n.t(
              "discourse_ai.mcp_app_setup.notes.approved_domains",
              domains: domains.presence&.join(", ") || I18n.t("discourse_ai.mcp_app_setup.none"),
              settings_url: "#{Discourse.base_url}/admin/config/mcp/settings",
            ),
          ]
        when "disabled"
          [
            I18n.t(
              "discourse_ai.mcp_app_setup.notes.pre_registered_only",
              clients_url: "#{Discourse.base_url}/admin/config/mcp/clients",
            ),
          ]
        else
          []
        end
      end

      # The apps connected to the user's account, whether each has the given
      # scopes, and whether it has to be approved again first, as happens
      # when new tools become available to it.
      def self.connections(user, scopes:)
        McpOauthAuthorization
          .where(user:, status: %w[active consent_required], revoked_at: nil)
          .includes(:client, :scope_records)
          .order(consented_at: :desc)
          .map do |authorization|
            {
              app: authorization.client.name,
              has_scopes: (scopes - authorization.scopes).empty?,
              needs_approval:
                authorization.status == "consent_required" || !authorization.consent_current?,
              connected_at: authorization.consented_at.iso8601,
            }
          end
      end
    end
  end
end
