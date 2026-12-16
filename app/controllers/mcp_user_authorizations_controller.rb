# frozen_string_literal: true

class McpUserAuthorizationsController < ApplicationController
  requires_login

  def index
    ensure_self!
    authorizations =
      current_user
        .mcp_oauth_authorizations
        .includes(:user, :client, :scope_records)
        .order(updated_at: :desc)
        .to_a
    statuses = DiscourseMcp::AuthorizationStatus.for(authorizations)
    usage = McpOauthAccessToken.usage_by_authorization_id(authorizations.map(&:id))
    render json: {
             authorizations:
               authorizations.map do |authorization|
                 serialize(
                   authorization,
                   status: statuses.fetch(authorization.id),
                   usage: usage.fetch(authorization.id),
                 )
               end,
           }
  end

  def destroy
    ensure_self!
    authorization = current_user.mcp_oauth_authorizations.find(params[:id])
    authorization.revoke!(by_user: current_user, reason: "user_revoked")
    head :no_content
  end

  private

  def ensure_self!
    raise Discourse::InvalidAccess if current_user.username_lower != params[:username].to_s.downcase
  end

  def serialize(authorization, status:, usage:)
    {
      id: authorization.id,
      client_name: authorization.client.name,
      client_id: authorization.client.client_id,
      resource: authorization.resource,
      status: status,
      scopes: authorization.scopes,
      authorized_at: authorization.consented_at,
      consented_at: authorization.consented_at,
      last_used_at: usage[:last_used_at],
      token_count: usage[:token_count],
    }
  end
end
