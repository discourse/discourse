# frozen_string_literal: true

module DiscourseDataExplorer
  class QueryVersionSerializer < ApplicationSerializer
    attributes :version_number, :name, :description, :sql, :run_count, :created_at

    has_one :user, serializer: BasicUserSerializer, embed: :objects
  end
end
