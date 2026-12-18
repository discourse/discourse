# frozen_string_literal: true

class AiMcpServer < ActiveRecord::Base
  MAX_TIMEOUT_SECONDS = 300
  AUTH_TYPES = %w[none header_secret oauth].freeze
  HEALTH_STATUSES = %w[unknown healthy error].freeze
  OAUTH_CLIENT_REGISTRATIONS = %w[client_metadata_document manual].freeze
  OAUTH_STATUSES = %w[disconnected connected refresh_failed error].freeze
  OAUTH_REAUTH_TRIGGER_FIELDS = %w[
    url
    oauth_client_registration
    oauth_client_id
    oauth_client_secret_ai_secret_id
    oauth_scopes
    oauth_authorization_params
    oauth_token_params
    oauth_require_refresh_token
  ].freeze

  belongs_to :ai_secret, optional: true
  belongs_to :created_by, class_name: "User", optional: true
  belongs_to :oauth_client_secret,
             class_name: "AiSecret",
             foreign_key: :oauth_client_secret_ai_secret_id,
             optional: true

  has_many :ai_agent_mcp_servers, dependent: :destroy
  has_many :ai_agents, through: :ai_agent_mcp_servers
  has_one :oauth_token,
          class_name: "AiMcpOauthToken",
          dependent: :destroy,
          inverse_of: :ai_mcp_server

  before_validation :normalize_auth_configuration

  validates :name, presence: true, uniqueness: true, length: { maximum: 100 }
  validates :description, presence: true, length: { maximum: 1000 }
  validates :url, presence: true, length: { maximum: 1000 }
  validates :auth_header, presence: true, length: { maximum: 100 }, if: :header_secret?
  validates :auth_scheme, length: { maximum: 100 }
  validates :auth_type, inclusion: { in: AUTH_TYPES }
  validates :oauth_client_registration, inclusion: { in: OAUTH_CLIENT_REGISTRATIONS }, if: :oauth?
  validates :oauth_status, inclusion: { in: OAUTH_STATUSES }, allow_blank: true
  validates :timeout_seconds,
            numericality: {
              only_integer: true,
              greater_than: 0,
              less_than_or_equal_to: MAX_TIMEOUT_SECONDS,
            }
  validates :last_health_status, inclusion: { in: HEALTH_STATUSES }, allow_blank: true

  validate :validate_ai_secret_id_exists
  validate :validate_oauth_client_secret_id_exists
  validate :validate_oauth_configuration
  validate :validate_oauth_advanced_configuration
  validate :validate_public_https_url

  after_commit :flush_tool_cache
  after_commit :clear_oauth_tokens_if_auth_type_changed
  after_commit :clear_oauth_credentials_if_configuration_changed
  after_destroy_commit :clear_oauth_tokens

  def auth_header_value
    if oauth?
      token = oauth_token_store.access_token
      return nil if token.blank?

      token_type = oauth_token_type.presence&.capitalize || "Bearer"
      return "#{token_type} #{token}"
    end

    return nil if ai_secret.blank?

    secret = ai_secret.secret
    return secret if auth_scheme.blank?

    "#{auth_scheme} #{secret}"
  end

  def healthy?
    last_health_status == "healthy"
  end

  def tool_definitions
    DiscourseAi::Mcp::ToolRegistry.tool_definitions_for(self)
  end

  def tools_for_serialization
    return @tools_for_serialization if instance_variable_defined?(:@tools_for_serialization)

    @tools_for_serialization =
      tool_definitions.filter_map do |definition|
        tool_name = definition["name"].to_s
        next if tool_name.blank?

        signature =
          DiscourseAi::Agents::Tools::Mcp.class_instance(id, tool_name, definition).signature
        json_schema = signature[:json_schema]

        {
          name: tool_name,
          title:
            definition["title"].presence || definition.dig("annotations", "title").presence ||
              tool_name.humanize,
          description: definition["description"].presence || signature[:description],
          parameters:
            (
              if json_schema.present?
                self.class.parameters_for_serialization(json_schema)
              else
                signature[:parameters]
              end
            ),
          json_schema: json_schema,
          token_count: DiscourseAi::Tokenizer::OpenAiCl100kTokenizer.size(signature.to_json),
        }
      end
  rescue StandardError
    @tools_for_serialization = []
  end

  def tool_count
    tools_for_serialization.length
  end

  def token_count
    tools_for_serialization.sum { |tool| tool[:token_count].to_i }
  end

  def refresh_tools!(raise_on_error: true)
    if instance_variable_defined?(:@tools_for_serialization)
      remove_instance_variable(:@tools_for_serialization)
    end
    DiscourseAi::Mcp::ToolRegistry.refresh!(self, raise_on_error: raise_on_error)
  end

  def none_auth?
    auth_type == "none"
  end

  def header_secret?
    auth_type == "header_secret"
  end

  def oauth?
    auth_type == "oauth"
  end

  def oauth_connected?
    oauth? && oauth_status == "connected" && oauth_token_store.access_token.present?
  end

  def available_for_agent?
    enabled? && (!oauth? || oauth_connected?)
  end

  def oauth_needs_refresh?
    oauth_access_token_expires_at.present? && oauth_access_token_expires_at <= 1.minute.from_now
  end

  def oauth_callback_url
    "#{Discourse.base_url}/admin/plugins/discourse-ai/ai-mcp-servers/oauth/callback"
  end

  def oauth_client_metadata_url
    "#{Discourse.base_url}/discourse-ai/mcp/oauth/client-metadata"
  end

  def admin_edit_url
    "#{Discourse.base_url}/admin/plugins/discourse-ai/ai-tools/mcp-servers/#{id}/edit"
  end

  def effective_oauth_client_id
    if oauth_client_registration == "manual"
      oauth_client_id.presence
    else
      oauth_client_id.presence || oauth_client_metadata_url
    end
  end

  def oauth_client_secret_value
    oauth_client_secret&.secret
  end

  def oauth_discovery_result
    return if oauth_authorization_endpoint.blank? || oauth_token_endpoint.blank?

    DiscourseAi::Mcp::OAuthDiscovery::Result.new(
      resource: url,
      resource_metadata_url: oauth_resource_metadata_url,
      issuer: oauth_issuer,
      authorization_endpoint: oauth_authorization_endpoint,
      token_endpoint: oauth_token_endpoint,
      revocation_endpoint: oauth_revocation_endpoint,
      registration_endpoint: oauth_registration_endpoint,
      token_endpoint_auth_methods_supported: oauth_token_endpoint_auth_methods_supported,
    )
  end

  def oauth_trust_target_changed?(discovery)
    existing = oauth_discovery_result
    return false if existing.nil?

    existing.trust_target != discovery.trust_target
  end

  def store_oauth_discovery!(discovery)
    transaction do
      clear_oauth_credentials! if oauth_trust_target_changed?(discovery) && has_oauth_credentials?
      update_columns(oauth_discovery_columns(discovery))
    end
  end

  def complete_oauth_authorization!(
    discovery:,
    access_token:,
    refresh_token:,
    token_type:,
    expires_in:,
    granted_scopes:,
    dynamic_registration: nil
  )
    transaction do
      columns =
        oauth_discovery_columns(discovery).merge(
          oauth_status: "connected",
          oauth_token_type: token_type.presence || "Bearer",
          oauth_access_token_expires_at:
            expires_in.present? ? Time.zone.now + expires_in.to_i.seconds : nil,
          oauth_granted_scopes: granted_scopes.presence || oauth_granted_scopes,
          oauth_last_authorized_at: Time.zone.now,
          oauth_last_refreshed_at: Time.zone.now,
          oauth_last_error: nil,
          last_health_status: "unknown",
          last_health_error: nil,
        )

      destroy_secret = false
      if oauth_client_registration != "manual" && dynamic_registration.present?
        client_id =
          dynamic_registration["client_id"].presence || dynamic_registration[:client_id].presence
        client_secret =
          dynamic_registration["client_secret"].presence ||
            dynamic_registration[:client_secret].presence
        columns[:oauth_client_id] = client_id
        if client_secret.present?
          columns[:oauth_client_secret_ai_secret_id] = upsert_dynamic_oauth_client_secret!(
            client_secret,
          ).id
        else
          columns[:oauth_client_secret_ai_secret_id] = nil
          destroy_secret = true
        end
      end

      oauth_token_store.write!(access_token: access_token, refresh_token: refresh_token)
      update_columns(columns)
      association(:oauth_client_secret).reset
      destroy_dynamic_oauth_client_secret! if destroy_secret
    end
  end

  def update_oauth_tokens!(access_token:, refresh_token:, token_type:, expires_in:, granted_scopes:)
    oauth_token_store.write!(access_token: access_token, refresh_token: refresh_token)

    update_columns(
      oauth_status: "connected",
      oauth_token_type: token_type.presence || "Bearer",
      oauth_access_token_expires_at:
        expires_in.present? ? Time.zone.now + expires_in.to_i.seconds : nil,
      oauth_granted_scopes: granted_scopes.presence || oauth_granted_scopes,
      oauth_last_authorized_at: oauth_last_authorized_at || Time.zone.now,
      oauth_last_refreshed_at: Time.zone.now,
      oauth_last_error: nil,
    )
  end

  def store_dynamic_registration!(client_id:, client_secret: nil)
    transaction do
      columns = { oauth_client_id: client_id }
      if client_secret.present?
        columns[:oauth_client_secret_ai_secret_id] = upsert_dynamic_oauth_client_secret!(
          client_secret,
        ).id
      else
        columns[:oauth_client_secret_ai_secret_id] = nil
      end
      update_columns(columns)
      association(:oauth_client_secret).reset
      destroy_dynamic_oauth_client_secret! if client_secret.blank?
    end
  end

  def mark_oauth_authorized!
    update_columns(
      oauth_status: "connected",
      oauth_last_authorized_at: Time.zone.now,
      oauth_last_refreshed_at: Time.zone.now,
      oauth_last_error: nil,
      last_health_status: "unknown",
      last_health_error: nil,
    )
  end

  # Returns whether anything was written, so callers can avoid repeating side effects.
  # The comparison happens in the UPDATE so concurrent or stale instances agree on that.
  def record_health_error!(message)
    attributes = {
      last_health_status: "error",
      last_health_error: message.to_s.truncate(1000),
      last_checked_at: Time.zone.now,
    }
    written =
      self
        .class
        .where(id: id)
        .where(
          "last_health_status IS DISTINCT FROM 'error' OR last_health_error IS DISTINCT FROM ?",
          attributes[:last_health_error],
        )
        .update_all(attributes)
        .positive?

    if written
      assign_attributes(attributes)
      clear_attribute_changes(attributes.keys)
    else
      reload
    end

    written
  end

  def mark_oauth_refresh_failed!(message)
    update_columns(oauth_status: "refresh_failed", oauth_last_error: message.to_s.truncate(1000))
  end

  def mark_oauth_error!(message)
    update_columns(oauth_status: "error", oauth_last_error: message.to_s.truncate(1000))
  end

  def record_oauth_error!(message)
    if oauth_connected?
      update_columns(oauth_last_error: message.to_s.truncate(1000))
    else
      mark_oauth_error!(message)
    end
  end

  def clear_oauth_credentials!
    transaction do
      oauth_token_store.clear!
      clear_dynamic_secret =
        oauth_client_registration != "manual" ||
          oauth_client_secret&.name == dynamic_oauth_client_secret_name
      columns = {
        oauth_status: "disconnected",
        oauth_token_type: nil,
        oauth_access_token_expires_at: nil,
        oauth_granted_scopes: nil,
        oauth_authorization_endpoint: nil,
        oauth_token_endpoint: nil,
        oauth_revocation_endpoint: nil,
        oauth_registration_endpoint: nil,
        oauth_token_endpoint_auth_methods_supported: [],
        oauth_issuer: nil,
        oauth_resource_metadata_url: nil,
        oauth_last_error: nil,
        oauth_last_authorized_at: nil,
        oauth_last_refreshed_at: nil,
      }
      columns[:oauth_client_id] = nil if oauth_client_registration != "manual"
      columns[:oauth_client_secret_ai_secret_id] = nil if clear_dynamic_secret
      update_columns(columns)
      association(:oauth_client_secret).reset if clear_dynamic_secret
      destroy_dynamic_oauth_client_secret! if clear_dynamic_secret
    end
  end

  def oauth_token_store
    @oauth_token_store ||= DiscourseAi::Mcp::OAuthTokenStore.new(self)
  end

  def self.public_https_url?(raw_url)
    uri = parse_public_uri(raw_url)
    return false if uri.nil?

    validate_hostname_public!(uri.hostname)
    true
  rescue SocketError, Timeout::Error, URI::InvalidURIError
    false
  end

  def self.parse_public_uri(raw_url)
    uri = URI.parse(raw_url.to_s.strip)
    return nil if uri.scheme != "https"
    return nil if uri.host.blank?
    return nil if uri.user.present? || uri.password.present?

    uri
  rescue URI::InvalidURIError
    nil
  end

  def self.validate_hostname_public!(hostname)
    normalized = hostname.to_s.downcase
    raise FinalDestination::SSRFError, "hostname missing" if normalized.blank?
    raise FinalDestination::SSRFError, "localhost is not allowed" if normalized == "localhost"

    ip = IPAddr.new(normalized)
    if !FinalDestination::SSRFDetector.ip_allowed?(ip)
      raise FinalDestination::SSRFError, "private IP is not allowed"
    end
  rescue IPAddr::InvalidAddressError
    FinalDestination::SSRFDetector.lookup_and_filter_ips(normalized)
  end

  def self.parameters_for_serialization(schema)
    properties = schema&.dig(:properties) || schema&.dig("properties")
    required_names = Array(schema&.dig(:required) || schema&.dig("required")).map(&:to_s)
    return [] if !properties.is_a?(Hash)

    properties.map do |name, definition|
      definition = definition.is_a?(Hash) ? definition : {}
      items = definition[:items] || definition["items"]

      {
        name: name.to_s,
        type: definition[:type] || definition["type"] || "object",
        description: definition[:description] || definition["description"],
        required: required_names.include?(name.to_s),
        enum: definition[:enum] || definition["enum"],
        item_type: items.is_a?(Hash) ? (items[:type] || items["type"]) : nil,
      }.compact
    end
  end

  private

  def normalize_auth_configuration
    self.auth_type = auth_type.presence || (ai_secret_id.present? ? "header_secret" : "none")
    self.auth_header = auth_header.presence || "Authorization"
    self.oauth_client_registration ||= "client_metadata_document" if oauth?
    if oauth?
      self.oauth_authorization_params = normalize_oauth_params(oauth_authorization_params)
      self.oauth_token_params = normalize_oauth_params(oauth_token_params)
      self.oauth_require_refresh_token = !!oauth_require_refresh_token
    else
      self.oauth_authorization_params = {}
      self.oauth_token_params = {}
      self.oauth_require_refresh_token = false
    end

    if !oauth?
      self.oauth_client_registration =
        oauth_client_registration.presence || "client_metadata_document"
    end

    self.ai_secret_id = nil if !header_secret?
  end

  def validate_ai_secret_id_exists
    return if ai_secret_id.blank? || AiSecret.exists?(ai_secret_id)

    errors.add(:ai_secret_id, I18n.t("discourse_ai.mcp_servers.secret_not_found"))
  end

  def validate_oauth_client_secret_id_exists
    if oauth_client_secret_ai_secret_id.blank? || AiSecret.exists?(oauth_client_secret_ai_secret_id)
      return
    end

    errors.add(
      :oauth_client_secret_ai_secret_id,
      I18n.t("discourse_ai.mcp_servers.secret_not_found"),
    )
  end

  def validate_oauth_configuration
    return unless oauth?

    if oauth_client_registration == "manual" && oauth_client_id.blank?
      errors.add(:oauth_client_id, I18n.t("discourse_ai.mcp_servers.oauth_client_id_required"))
    end
  end

  def validate_oauth_advanced_configuration
    return unless oauth?

    if !oauth_authorization_params.is_a?(Hash)
      errors.add(
        :oauth_authorization_params,
        I18n.t("discourse_ai.mcp_servers.oauth_authorization_params_invalid"),
      )
    end

    if !oauth_token_params.is_a?(Hash)
      errors.add(:oauth_token_params, I18n.t("discourse_ai.mcp_servers.oauth_token_params_invalid"))
    end
  end

  def validate_public_https_url
    uri = self.class.parse_public_uri(url)

    if uri.nil?
      errors.add(:url, I18n.t("discourse_ai.mcp_servers.invalid_url_not_https"))
      return
    end

    self.class.validate_hostname_public!(uri.hostname)
  rescue SocketError, Timeout::Error, URI::InvalidURIError
    errors.add(:url, I18n.t("discourse_ai.mcp_servers.invalid_url_not_reachable"))
  end

  def flush_tool_cache
    if instance_variable_defined?(:@tools_for_serialization)
      remove_instance_variable(:@tools_for_serialization)
    end
    DiscourseAi::Mcp::ToolRegistry.invalidate!(id)
    AiAgent.agent_cache.flush!
  end

  def clear_oauth_tokens_if_auth_type_changed
    previous_auth_type = previous_changes["auth_type"]&.first
    return if previous_auth_type != "oauth" || oauth?

    clear_oauth_credentials!
  end

  def clear_oauth_credentials_if_configuration_changed
    return unless oauth?
    return if (previous_changes.keys & OAUTH_REAUTH_TRIGGER_FIELDS).blank?

    clear_oauth_credentials!
  end

  def clear_oauth_tokens
    oauth_token_store.clear!
    destroy_dynamic_oauth_client_secret!
  end

  def oauth_discovery_columns(discovery)
    {
      oauth_authorization_endpoint: discovery.authorization_endpoint,
      oauth_token_endpoint: discovery.token_endpoint,
      oauth_revocation_endpoint: discovery.revocation_endpoint,
      oauth_registration_endpoint: discovery.registration_endpoint,
      oauth_issuer: discovery.issuer,
      oauth_resource_metadata_url: discovery.resource_metadata_url,
      oauth_token_endpoint_auth_methods_supported:
        Array(discovery.token_endpoint_auth_methods_supported),
      oauth_last_error: nil,
    }
  end

  def has_oauth_credentials?
    oauth_token_store.access_token.present? || oauth_token_store.refresh_token.present? ||
      oauth_status != "disconnected" ||
      (
        oauth_client_registration != "manual" &&
          (oauth_client_id.present? || oauth_client_secret_ai_secret_id.present?)
      )
  end

  def dynamic_oauth_client_secret_name
    "mcp_dynamic_#{id}_client_secret"
  end

  def upsert_dynamic_oauth_client_secret!(client_secret)
    AiSecret
      .find_or_initialize_by(name: dynamic_oauth_client_secret_name)
      .tap do |secret|
        secret.secret = client_secret
        secret.save!
      end
  end

  def destroy_dynamic_oauth_client_secret!
    secret = AiSecret.find_by(name: dynamic_oauth_client_secret_name)
    secret.destroy! if secret.present? && !secret.in_use?
  end

  def normalize_oauth_params(value)
    return {} if value.blank?

    value.is_a?(Hash) ? value : value.to_h
  rescue NoMethodError, TypeError
    value
  end
end

# == Schema Information
#
# Table name: ai_mcp_servers
#
#  id                                          :bigint           not null, primary key
#  auth_header                                 :string(100)      default("Authorization"), not null
#  auth_scheme                                 :string(100)      default("Bearer"), not null
#  auth_type                                   :string(50)       default("header_secret"), not null
#  description                                 :string(1000)     not null
#  enabled                                     :boolean          default(TRUE), not null
#  last_checked_at                             :datetime
#  last_health_error                           :string(1000)
#  last_health_status                          :string(50)
#  last_tools_synced_at                        :datetime
#  name                                        :string(100)      not null
#  oauth_access_token_expires_at               :datetime
#  oauth_authorization_endpoint                :string(1000)
#  oauth_authorization_params                  :jsonb            not null
#  oauth_client_registration                   :string(50)       default("client_metadata_document")
#  oauth_granted_scopes                        :string(2000)
#  oauth_issuer                                :string(1000)
#  oauth_last_authorized_at                    :datetime
#  oauth_last_error                            :string(1000)
#  oauth_last_refreshed_at                     :datetime
#  oauth_registration_endpoint                 :string(1000)
#  oauth_require_refresh_token                 :boolean          default(FALSE), not null
#  oauth_resource_metadata_url                 :string(1000)
#  oauth_revocation_endpoint                   :string(1000)
#  oauth_scopes                                :string(2000)
#  oauth_status                                :string(50)       default("disconnected"), not null
#  oauth_token_endpoint                        :string(1000)
#  oauth_token_endpoint_auth_methods_supported :jsonb            not null
#  oauth_token_params                          :jsonb            not null
#  oauth_token_type                            :string(100)
#  protocol_version                            :string(100)
#  server_capabilities                         :jsonb            not null
#  timeout_seconds                             :integer          default(30), not null
#  url                                         :string(1000)     not null
#  created_at                                  :datetime         not null
#  updated_at                                  :datetime         not null
#  ai_secret_id                                :bigint
#  created_by_id                               :integer
#  oauth_client_id                             :string(1000)
#  oauth_client_secret_ai_secret_id            :bigint
#
# Indexes
#
#  index_ai_mcp_servers_on_ai_secret_id                      (ai_secret_id)
#  index_ai_mcp_servers_on_name                              (name) UNIQUE
#  index_ai_mcp_servers_on_oauth_client_secret_ai_secret_id  (oauth_client_secret_ai_secret_id)
#
