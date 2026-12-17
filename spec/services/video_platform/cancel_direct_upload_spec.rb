# frozen_string_literal: true

RSpec.describe VideoPlatform::CancelDirectUpload do
  describe described_class::Contract, type: :model do
    it { is_expected.to validate_presence_of(:token) }
  end

  describe ".call" do
    subject(:result) { described_class.call(params:, **dependencies) }

    fab!(:uploader, :user)
    fab!(:acting_user) { uploader }
    fab!(:upload) do
      SiteSetting.authorized_extensions = "mp4"
      Fabricate(:video_upload, user: uploader, url: "", skip_video_conversion: true)
    end
    fab!(:video_asset) { Fabricate(:direct_video_asset, upload:) }

    let(:params) { { token: } }
    let(:dependencies) { { guardian: } }
    let(:guardian) { acting_user.guardian }
    let(:token) { video_asset.token }

    context "when the contract is invalid" do
      let(:token) { nil }

      it { is_expected.to fail_a_contract }
    end

    context "when the token matches no video" do
      let(:token) { "unknown-token" }

      it { is_expected.to fail_to_find_a_model(:video_asset) }
    end

    context "when the video was sent by another user" do
      fab!(:acting_user, :user)

      it { is_expected.to fail_to_find_a_model(:video_asset) }
    end

    context "when the video was not sent directly to its provider" do
      fab!(:video_asset) do
        SiteSetting.authorized_extensions = "mp4"
        Fabricate(
          :video_asset,
          upload: Fabricate(:video_upload, user: uploader, skip_video_conversion: true),
        )
      end

      it { is_expected.to fail_to_find_a_model(:video_asset) }
    end

    context "when the upload is already in use" do
      fab!(:post)
      fab!(:upload_reference) { Fabricate(:upload_reference, upload:, target: post) }

      it { is_expected.to fail_a_policy(:upload_not_in_use) }
    end

    context "when everything is ok" do
      it { is_expected.to run_successfully }

      it "destroys the upload" do
        expect { result }.to change { Upload.exists?(upload.id) }.from(true).to(false)
      end

      it "destroys the video asset" do
        expect { result }.to change { VideoAsset.exists?(video_asset.id) }.from(true).to(false)
      end

      it "asks the provider to drop the video" do
        expect_enqueued_with(
          job: :delete_video_asset_storage,
          args: {
            video_provider_id: video_asset.video_provider_id,
            external_upload_id: video_asset.external_upload_id,
          },
        ) { result }
      end
    end
  end
end
