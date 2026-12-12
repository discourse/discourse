# frozen_string_literal: true

module JsonApiKit
  module Endpoints
    UndocumentableRoute = Class.new(StandardError)

    def self.from_routes(routes = Rails.application.routes.routes)
      routes.map { Route.new(it) }.select(&:kit?).flat_map(&:endpoints).freeze
    end
  end
end
