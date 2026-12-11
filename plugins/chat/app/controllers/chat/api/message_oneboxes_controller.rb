# frozen_string_literal: true

module Chat
  class Api::MessageOneboxesController < ApiController
    def create
      raise Discourse::NotFound if !MessageOneboxes.viewer_permissions?

      links = params.expect(links: [%i[url block]])
      raise Discourse::InvalidParameters.new(:links) if links.size > MessageOneboxes::MAX_LINKS

      response.headers["Cache-Control"] = "no-store"
      render json: { oneboxes: MessageOneboxes.lookup(links, guardian) }
    end
  end
end
