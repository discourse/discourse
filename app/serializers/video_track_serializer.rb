# frozen_string_literal: true

class VideoTrackSerializer < ApplicationSerializer
  attributes :id, :kind, :language, :label, :source, :url

  def url
    object.public_url
  end
end
