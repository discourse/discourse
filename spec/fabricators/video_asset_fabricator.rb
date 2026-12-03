# frozen_string_literal: true

Fabricator(:video_provider) do
  name { sequence(:video_provider_name) { |i| "Video provider #{i}" } }
  adapter "remote_transcoder"
end

Fabricator(:direct_video_provider, from: :video_provider) do
  adapter "mux"
  credentials { { token_id: "id", token_secret: "secret" } }
end

Fabricator(:video_asset) do
  upload { Fabricate(:video_upload, skip_video_conversion: true) }
  video_provider
  state :queued
end

Fabricator(:direct_video_asset, from: :video_asset) do
  upload { Fabricate(:video_upload, url: "", skip_video_conversion: true) }
  video_provider { Fabricate(:direct_video_provider) }
  state :pending_upload
  external_upload_id { sequence(:external_upload_id) { |i| "upload_#{i}" } }
end
