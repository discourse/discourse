# frozen_string_literal: true

module Chat
  class Api::MessageOneboxesController < ApiController
    def index
      raise Discourse::NotFound if !MessageOneboxes.viewer_permissions?

      links = params.expect(links: [%i[url block]])
      raise Discourse::InvalidParameters.new(:links) if links.size > MessageOneboxes::MAX_LINKS

      response.headers["Cache-Control"] = "no-store"
      include_media = params[:include_media] == "true"
      previews = links.map { |link| { url: link[:url], block: link[:block] == "true" } }
      render json: { oneboxes: MessageOneboxes.lookup(previews, guardian, include_media:) }
    end
  end
end
