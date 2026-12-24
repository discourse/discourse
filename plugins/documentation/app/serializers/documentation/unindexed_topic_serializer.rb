# frozen_string_literal: true

module Documentation
  class UnindexedTopicSerializer < ApplicationSerializer
    attributes :id, :title, :slug, :category_id
  end
end
