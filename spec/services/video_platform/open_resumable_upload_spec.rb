# frozen_string_literal: true

RSpec.describe VideoPlatform::OpenResumableUpload do
  describe described_class::Contract, type: :model do
    it { is_expected.to validate_presence_of(:token) }
  end

  describe ".call" do
    subject(:result) { described_class.call(params:, **dependencies) }

    fab!(:uploader, :user)
    fab!(:acting_user) { uploader }
    fab!(:video_provider) do
      Fabricate(
        :video_provider,
        adapter: "cloudflare_stream",
        config: {
          "account_id" => "acct_123",
          "customer_subdomain" => "customer-abc.cloudflarestream.com",
        },
        credentials: {
          api_token: "cf_tok_123",
        },
      )
    end
    fab!(:upload) do
      SiteSetting.authorized_extensions = "mp4"
      Fabricate(:video_upload, user: uploader, url: "", skip_video_conversion: true)
    end
    fab!(:video_asset) do
      Fabricate(:direct_video_asset, upload:, video_provider:, external_upload_id: nil)
    end

    let(:params) { { token: } }
    let(:dependencies) { { guardian: } }
    let(:guardian) { acting_user.guardian }
    let(:token) { video_asset.token }
    let(:provider_upload_url) { "https://upload.cloudflarestream.com/tus/abc" }
    let(:provider_response) do
      {
        status: 201,
        headers: {
          "Location" => provider_upload_url,
          "stream-media-id" => "cf_uid_1",
        },
      }
    end

    before do
      stub_request(
        :post,
        "https://api.cloudflare.com/client/v4/accounts/acct_123/stream?direct_user=true",
      ).to_return(provider_response)
    end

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

    context "when the video is no longer waiting for its file" do
      before { video_asset.update!(state: :queued) }

      it { is_expected.to fail_a_policy(:awaiting_its_file) }
    end

    context "when the upload was already opened" do
      before { video_asset.update!(external_upload_id: "cf_uid_0") }

      it { is_expected.to fail_a_policy(:awaiting_its_file) }
    end

    context "when the provider does not open uploads itself" do
      fab!(:direct_video_provider)

      before { video_asset.update!(video_provider: direct_video_provider) }

      it { is_expected.to fail_to_find_a_model(:upload_url) }
    end

    context "when the provider refuses the upload" do
      let(:provider_response) { { status: 500 } }

      it { is_expected.to fail_to_find_a_model(:upload_url) }

      it "leaves the video without an upload to follow" do
        result
        expect(video_asset.reload.external_upload_id).to be_nil
      end
    end

    context "when everything is ok" do
      it { is_expected.to run_successfully }

      it "returns the address the provider opened" do
        expect(result[:upload_url]).to eq(provider_upload_url)
      end

      it "records the provider's id for the video" do
        result
        expect(video_asset.reload).to have_attributes(
          external_upload_id: "cf_uid_1",
          external_asset_id: "cf_uid_1",
        )
      end
    end
  end
end
