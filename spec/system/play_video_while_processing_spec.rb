# frozen_string_literal: true

RSpec.describe "Play video while processing" do
  fab!(:user) { Fabricate(:user, refresh_auto_groups: true) }
  fab!(:provider) do
    VideoProvider.create!(name: "Worker", adapter: "remote_transcoder", is_default: true)
  end
  fab!(:upload) do
    SiteSetting.authorized_extensions = "webm"
    UploadCreator.new(file_from_fixtures("small.webm", "media"), "small.webm").create_for(user.id)
  end
  fab!(:post) do
    post = Fabricate(:post, user: user, raw: "![small.webm|video](#{upload.short_url})")
    post.link_post_uploads
    post
  end
  fab!(:asset) do
    VideoAsset.create!(
      upload: upload,
      video_provider: provider,
      state: :processing,
      progress_percent: 40,
    )
  end

  let(:video_player) { PageObjects::Components::VideoPlayer.new }

  before { sign_in(user) }

  it "lets a reader watch the upload and follow its progress until the streaming version is ready" do
    visit(post.url)

    expect(video_player).to have_processing_notice("40%")

    video_player.play
    expect(video_player).to have_video_loaded

    asset.update!(progress_percent: 80)
    asset.publish_status_update!
    expect(video_player).to have_processing_notice("80%")

    asset.update!(state: :ready, progress_percent: 100)
    asset.publish_status_update!
    expect(video_player).to have_no_processing_notice
  end

  it "asks a reader to wait for a video that the provider hosts" do
    upload.update_columns(url: "")
    post.rebake!

    visit(post.url)

    expect(video_player).to have_processing_card("40%")
  end
end
