# frozen_string_literal: true

module AdminFeatureSummaries
  # Developers › MCP server: the endpoint, what it exposes, who uses it and
  # what's left to set up.
  class McpServer < Base
    TAB_URL = "/admin/features/developers/mcp-server"

    def as_json(*)
      enabled = SiteSetting.mcp_server_enabled
      exposed = exposed_primitives
      clients = approved_oauth_client_count
      schema_bytes = exposed.sum { JSON.generate(_1.input_schema).bytesize }

      {
        # Off needs no pill: the header's switch already says so.
        status: (enabled ? { state: "on", label: t("mcp_server.status.available") } : nil),
        facts: [
          { label: t("mcp_server.endpoint"), value: DiscourseMcp.resource_url, copy: true },
          { label: t("mcp_server.protocol"), value: DiscourseMcp::PROTOCOL_VERSION },
          { label: t("mcp_server.server_version"), value: Discourse::VERSION::STRING },
        ],
        numbers: [
          {
            heading: t("mcp_server.catalog"),
            items: [
              { label: t("mcp_server.tools"), value: exposed.count { _1.kind == :tool } },
              {
                label: t("mcp_server.resources"),
                value: exposed.count { %i[resource resource_template].include?(_1.kind) },
              },
              { label: t("mcp_server.prompts"), value: exposed.count { _1.kind == :prompt } },
              {
                label: t("mcp_server.schema_size"),
                value: schema_bytes,
                formatted: t("mcp_server.schema_size_value", bytes: schema_bytes),
              },
            ],
          },
          {
            heading: t("mcp_server.usage"),
            items: [
              { label: t("mcp_server.approved_oauth_clients"), value: clients },
              { label: t("mcp_server.authorizations"), value: McpOauthAuthorization.active.count },
              { label: t("mcp_server.tokens"), value: McpOauthAccessToken.usable.count },
              {
                label: t("mcp_server.errors"),
                value:
                  McpAuditLog
                    .where("occurred_at > ?", 24.hours.ago)
                    .where.not(outcome: "success")
                    .count,
              },
            ],
          },
        ],
        checklist: [
          {
            label: I18n.t("mcp.admin.site_enabled"),
            complete: enabled,
            url: "#{TAB_URL}/settings",
          },
          {
            label: I18n.t("mcp.admin.primitives_enabled"),
            complete: exposed.present?,
            url: "#{TAB_URL}/capabilities",
          },
          {
            label: I18n.t("mcp.admin.client_registered"),
            complete: clients.positive?,
            url: "#{TAB_URL}/oauth-clients",
          },
        ],
      }.compact
    end

    private

    def exposed_primitives
      McpPrimitive.exposed.filter_map do |policy|
        primitive = DiscourseMcp.registry.find(policy.kind, policy.identifier)
        primitive if primitive&.available?
      end
    end

    # Same count as Admin::McpController#overview, which today's MCP page
    # still reads while the new navigation is off.
    def approved_oauth_client_count
      approved = McpOauthClient.where(trust_state: "approved")
      non_dcr = approved.where.not(registration_type: "dcr")
      return non_dcr.count if !DiscourseMcp::OAuth::ClientRegistration.allowed?

      dcr =
        approved
          .where(registration_type: "dcr")
          .where(admin_managed: true)
          .or(
            approved.where(registration_type: "dcr").where(
              id: McpOauthAuthorization.select(:mcp_oauth_client_id),
            ),
          )
      non_dcr.or(dcr).count
    end
  end
end
