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
      # when new tools become available to it. Given the tools apps are
      # offered, also whether each app's live tokens can call any of them, and
      # the setup guide in particular.
      def self.connections(user, scopes: nil, tools: nil)
        authorizations =
          McpOauthAuthorization
            .where(user:, status: %w[active consent_required], revoked_at: nil)
            .includes(:client, :scope_records, :user)
            .order(consented_at: :desc)
            .to_a
        token_scopes = credential_scopes(authorizations.map(&:id))
        # without a live token, only the grant itself can be judged
        grant_statuses =
          DiscourseMcp::AuthorizationStatus.for(authorizations.reject { token_scopes.key?(it.id) })
        by_token = token_statuses(authorizations, token_scopes)
        guide = tools&.select { it.identifier == DiscourseMcp::Server::SETUP_GUIDE_TOOL }

        authorizations.map do |authorization|
          statuses = by_token.fetch(authorization.id, {})
          working = statuses.select { |_, status| status == "active" }.keys
          # what the server makes of it, e.g. "active" or "client_blocked"
          status =
            working.any? ? "active" : statuses.values.first || grant_statuses[authorization.id]
          # only meaningful for a token the server would accept
          check_tools = tools.present? && working.any?
          {
            app: authorization.client.name.to_s.truncate(MAX_APP_NAME_LENGTH),
            has_scopes: ((scopes - authorization.scopes).empty? if scopes),
            needs_approval: status == "consent_required",
            status:,
            has_credentials: token_scopes.key?(authorization.id),
            can_call_tools: (working.any? { covers_any?(it, tools) } if check_tools),
            can_call_setup_guide: (working.any? { covers_any?(it, guide) } if check_tools),
            connected_at: authorization.consented_at.iso8601,
          }.compact
        end
      end

      # Judges each live token by its own scopes, as the server does when an
      # app calls it. Authorizations are checked together, one token apiece
      # per round, rather than token by token.
      def self.token_statuses(authorizations, token_scopes)
        sets = authorizations.to_h { [it.id, token_scopes.fetch(it.id, []).to_a] }
        rounds = sets.values.map(&:size).max || 0

        rounds
          .times
          .each_with_object(Hash.new { |hash, id| hash[id] = {} }) do |round, result|
            batch = authorizations.select { sets[it.id][round] }
            statuses =
              DiscourseMcp::AuthorizationStatus.for(
                batch,
                scopes_by_authorization_id: batch.to_h { [it.id, sets[it.id][round]] },
              )
            batch.each { result[it.id][sets[it.id][round]] = statuses.fetch(it.id) }
          end
      end
      private_class_method :token_statuses

      # The tools apps are offered: turned on and working on this site.
      def self.exposed_tools
        exposed = McpPrimitive.exposed.where(kind: "tool").pluck(:identifier).to_set
        return [] if exposed.empty?

        DiscourseMcp
          .registry
          .all(:tool)
          .select { |tool| exposed.include?(tool.identifier) && tool.available? }
      end

      # Whether the user may grant an app the access at least one of the tools
      # needs.
      def self.can_use_any?(user, tools)
        covers_any?(eligible_scopes(user), tools)
      end

      # The scopes the user may grant apps. Until access rules are saved for
      # administrators they get every scope; working that out here doesn't
      # save them, which DiscourseMcp::Access would.
      def self.eligible_scopes(user)
        if user.admin? && !McpGroupScope.exists?(group_id: Group::AUTO_GROUPS[:admins])
          if !DiscourseMcp::Access.user_available?(user) || AnonymousUser.exists?(user_id: user.id)
            return []
          end
          return DiscourseMcp.registry.scopes | [DiscourseMcp::INITIAL_SCOPE]
        end

        DiscourseMcp::Access.eligible_scopes(user)
      end
      private_class_method :eligible_scopes

      def self.covers_any?(scopes, tools)
        tools.any? { |tool| (tool.required_scopes - scopes).empty? }
      end
      private_class_method :covers_any?
    end
  end
end
