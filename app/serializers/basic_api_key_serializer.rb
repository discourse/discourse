# frozen_string_literal: true

class BasicApiKeySerializer < ApplicationSerializer
  attributes :id,
             :truncated_key,
             :scope_mode,
             :description,
             :created_at,
             :last_used_at,
             :revoked_at,
             :expires_at,
             :ip_access

  has_one :user, serializer: BasicUserSerializer, embed: :objects
  has_one :created_by, serializer: BasicUserSerializer, embed: :objects
end
