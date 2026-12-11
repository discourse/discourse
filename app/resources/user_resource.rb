# frozen_string_literal: true

class UserResource < JsonApiKit::Resource
  attribute :username, :string
  attribute :avatar_template, :string
end
