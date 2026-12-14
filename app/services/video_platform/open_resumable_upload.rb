# frozen_string_literal: true

module VideoPlatform
  # Asks the provider for the address a browser sends a direct upload's bytes to.
  class OpenResumableUpload
    include Service::Base

    params do
      attribute :token, :string

      validates :token, presence: true
    end

    lock(:token) do
      model :video_asset
      policy :awaiting_its_file
      model :upload_url, :open_upload_at_provider
    end

    private

    def fetch_video_asset(params:, guardian:)
      return nil if guardian.user.blank?
      VideoAsset.sent_directly_by(guardian.user).find_by(token: params.token)
    end

    def awaiting_its_file(video_asset:)
      !SiteSetting.secure_uploads? && video_asset.state_pending_upload? &&
        video_asset.external_upload_id.blank?
    end

    def open_upload_at_provider(video_asset:)
      video_asset.adapter_instance.open_resumable_upload(video_asset)
    end
  end
end
