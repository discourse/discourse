# frozen_string_literal: true

Fabricator(:video_thumbnail) do
  upload { Fabricate(:upload, extension: "mp4") }
  thumbnail_upload { Fabricate(:image_upload) }
end
