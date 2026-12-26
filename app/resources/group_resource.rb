# frozen_string_literal: true

class GroupResource < JsonApiKit::Resource
  attribute :name

  filter :name
  sort :name
end
