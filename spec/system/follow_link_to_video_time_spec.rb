# frozen_string_literal: true

RSpec.describe "Follow a link to a time in a video" do
  fab!(:user) { Fabricate(:user, refresh_auto_groups: true) }
  fab!(:provider) do
    VideoProvider.create!(name: "Worker", adapter: "remote_transcoder", is_default: true)
  end
  fab!(:upload) do
    SiteSetting.authorized_extensions = "webm"
    UploadCreator.new(file_from_fixtures("small.webm", "media"), "small.webm").create_for(user.id)
  end
  fab!(:topic) { Fabricate(:topic, user: user) }
  fab!(:post) do
    video = "![small.webm|video](#{upload.short_url})"
    text = Array.new(60) { |line| "A line of text number #{line} between the videos." }.join("\n\n")
    post = Fabricate(:post, topic: topic, user: user, raw: "#{video}\n\n#{text}\n\n#{video}")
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

  it "starts the video the link asks for at the time it asks for" do
    visit("#{topic.relative_url}?t=2&v=2")

    expect(video_player).to have_started_at(2, video: 2)
    expect(video_player).to have_focused_video_in_view(video: 2)
    expect(video_player).to have_poster(video: 1)
    expect(page).to have_current_path(topic.relative_url)
  end

  it "starts a video already on the page when a link to it is followed from another post" do
    Fabricate(:post, topic: topic, user: user, raw: "[The part I mean](#{topic.url}?t=1)")

    visit("#{topic.relative_url}/2")
    expect(video_player).to have_poster(video: 1)

    click_link("The part I mean")

    expect(video_player).to have_started_at(1, video: 1)
    expect(video_player).to have_focused_video_in_view(video: 1)
    expect(video_player).to have_poster(video: 2)
  end
end
