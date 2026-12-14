# frozen_string_literal: true

class ApiKeySerializer < ApplicationSerializer
  attributes :id,
             :key,
             :truncated_key,
             :description,
             :scope_mode,
             :last_used_at,
             :created_at,
             :updated_at,
             :revoked_at,
             :expires_at,
             :allowed_ips,
             :default_allowed_ips,
             :allowed_ips_invalid,
             :default_allowed_ips_invalid

  has_one :user, serializer: BasicUserSerializer, embed: :objects
  has_one :created_by, serializer: BasicUserSerializer, embed: :objects
  has_many :api_key_scopes, serializer: ApiKeyScopeSerializer, embed: :objects

  def allowed_ips
    object.allowed_ips_acl
  end

  def allowed_ips_invalid
    object.allowed_ips_invalid?
  end

  # Kept off client site settings (the list is sensitive); exposed only on
  # admin-only API key responses.
  def default_allowed_ips
    ApiKey.formatted_default_allowed_ips
  end

  def default_allowed_ips_invalid
    ApiKey.default_allowed_ips_invalid?
  end

  def include_user_id?
    !object.user_id.nil?
  end

  def include_key?
    # Only available when first created. Not stored in db
    object.key_available?
  end
end
