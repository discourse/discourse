# frozen_string_literal: true

module VideoPlatform
  # Discards a video a user sent straight to its provider, before it is used anywhere.
  # The provider is told to drop it too, so it is neither kept nor billed.
  class CancelDirectUpload
    include Service::Base

    params do
      attribute :token, :string

      validates :token, presence: true
    end

    model :video_asset
    policy :upload_not_in_use
    step :discard_upload

    private

    def fetch_video_asset(params:, guardian:)
      return nil if guardian.user.blank?
      VideoAsset.sent_directly_by(guardian.user).find_by(token: params.token)
    end

    def upload_not_in_use(video_asset:)
      video_asset.upload.upload_references.none?
    end

    def discard_upload(video_asset:)
      video_asset.upload.destroy!
    end
  end
end
