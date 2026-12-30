# frozen_string_literal: true

require_relative "../support/live_fake_media"

# Uses two independent Chromium sessions and native RTCPeerConnection.
# Only microphone/camera/screen capture is faked.
describe "Live simultaneous camera and screen share", allow_network: ["*.local"] do
  with_select_controls(false)

  fab!(:first_user) { Fabricate(:user, trust_level: TrustLevel[2]) }
  fab!(:second_user) { Fabricate(:user, trust_level: TrustLevel[2]) }
  fab!(:room) do
    Fabricate(:live_room, name: "Presentation Room", creator: first_user, public: true)
  end

  before do
    SiteSetting.live_enabled = true
    SiteSetting.live_mesh_privacy_warning_enabled = false
    SiteSetting.live_stun_servers = ""
    SiteSetting.live_allowed_groups =
      "#{Group::AUTO_GROUPS[:anonymous_users]}|#{Group::AUTO_GROUPS[:logged_in_users]}"
  end

  def join_room_page
    visit("/live/r/#{room.slug}")
    click_button(I18n.t("js.live.room.join"))
    expect(page).to have_css(".live-room-page__leave")
  end

  def open_video_menu
    find("button[data-identifier='live-video-menu']").click
    expect(page).to have_css(".fk-d-menu[data-identifier='live-video-menu']")
  end

  def video_dimensions(selector, timeout: 15)
    page.evaluate_async_script(<<~JS, selector, timeout * 1000)
      const [sel, timeoutMs, done] = arguments;
      const startedAt = performance.now();
      const poll = () => {
        const video = document.querySelector(sel);
        if (video && video.videoWidth > 0 && video.videoHeight > 0) {
          done([video.videoWidth, video.videoHeight]);
          return;
        }
        if (performance.now() - startedAt > timeoutMs) {
          done(null);
          return;
        }
        setTimeout(poll, 100);
      };
      poll();
    JS
  end

  it "delivers simultaneous camera and screen share in both mesh directions" do
    using_session(:offerer) do
      sign_in(first_user)
      install_live_fake_media
      join_room_page

      click_button(I18n.t("js.live.video.camera_on"))
      click_button(I18n.t("js.live.video.screen_share_start"))

      cam_sel =
        ".live-video-tile.--video[data-user-id='#{first_user.id}'][data-tile-kind='camera'] video.live-video-tile__video"
      screen_sel =
        ".live-video-tile.--video.--screen[data-user-id='#{first_user.id}'][data-tile-kind='screen'] video.live-video-tile__video"

      expect(page).to have_css(cam_sel)
      expect(page).to have_css(screen_sel)
      expect(live_media_track_live?(cam_sel, kind: :video, timeout: 10)).to eq(true)
      expect(live_media_track_live?(screen_sel, kind: :video, timeout: 10)).to eq(true)
    end

    using_session(:answerer) do
      sign_in(second_user)
      install_live_fake_media
      join_room_page

      remote_screen_sel =
        ".live-room-page__presentation-main .live-video-tile.--video.--screen[data-user-id='#{first_user.id}'][data-tile-kind='screen'] video.live-video-tile__video"
      remote_cam_sel =
        ".live-room-page__presentation-rail .live-video-tile.--video[data-user-id='#{first_user.id}'][data-tile-kind='camera'] video.live-video-tile__video"

      expect(page).to have_css(".live-room-page.--presentation", wait: 10)
      expect(page).to have_css(remote_screen_sel, wait: 10)
      expect(page).to have_css(remote_cam_sel, wait: 10)
      expect(live_media_track_live?(remote_screen_sel, kind: :video, timeout: 15)).to eq(true)
      expect(live_media_track_live?(remote_cam_sel, kind: :video, timeout: 15)).to eq(true)

      screen_dims = video_dimensions(remote_screen_sel)
      cam_dims = video_dimensions(remote_cam_sel)
      expect(screen_dims).to be_present
      expect(cam_dims).to be_present
      expect(screen_dims[0]).to be > cam_dims[0]

      # Answerer also shares both camera and screen simultaneously.
      click_button(I18n.t("js.live.video.camera_on"))
      click_button(I18n.t("js.live.video.screen_share_start"))

      expect(page).to have_css(
        ".live-video-tile.--video[data-user-id='#{second_user.id}'][data-tile-kind='camera'] video.live-video-tile__video",
      )
      expect(page).to have_css(
        ".live-video-tile.--video.--screen[data-user-id='#{second_user.id}'][data-tile-kind='screen'] video.live-video-tile__video",
      )
    end

    using_session(:offerer) do
      remote_screen_sel =
        ".live-room-page__presentation-main .live-video-tile.--video.--screen[data-user-id='#{second_user.id}'][data-tile-kind='screen'] video.live-video-tile__video"
      remote_cam_sel =
        ".live-room-page__presentation-rail .live-video-tile.--video[data-user-id='#{second_user.id}'][data-tile-kind='camera'] video.live-video-tile__video"

      expect(page).to have_css(".live-room-page.--presentation", wait: 10)
      expect(page).to have_css(remote_screen_sel, wait: 10)
      expect(page).to have_css(remote_cam_sel, wait: 10)
      expect(live_media_track_live?(remote_screen_sel, kind: :video, timeout: 15)).to eq(true)
      expect(live_media_track_live?(remote_cam_sel, kind: :video, timeout: 15)).to eq(true)

      screen_dims = video_dimensions(remote_screen_sel)
      cam_dims = video_dimensions(remote_cam_sel)
      expect(screen_dims).to be_present
      expect(cam_dims).to be_present
      expect(screen_dims[0]).to be > cam_dims[0]
    end

    using_session(:answerer) do
      click_button(I18n.t("js.live.video.screen_share_stop"))
      expect(page).to have_no_css(
        ".live-video-tile[data-user-id='#{second_user.id}'][data-tile-kind='screen']",
      )
      expect(page).to have_css(
        ".live-video-tile.--video[data-user-id='#{second_user.id}'][data-tile-kind='camera'] video.live-video-tile__video",
      )
    end
  end

  it "lets the user toggle keeping the camera while screen sharing from the camera submenu" do
    sign_in(first_user)
    install_live_fake_media
    join_room_page

    click_button(I18n.t("js.live.video.camera_on"))
    click_button(I18n.t("js.live.video.screen_share_start"))

    cam_tile = ".live-video-tile.--video[data-user-id='#{first_user.id}'][data-tile-kind='camera']"
    screen_tile =
      ".live-video-tile.--video.--screen[data-user-id='#{first_user.id}'][data-tile-kind='screen']"

    expect(page).to have_css(cam_tile)
    expect(page).to have_css(screen_tile)

    open_video_menu
    within(".fk-d-menu[data-identifier='live-video-menu']") do
      checkbox = find(".live-call-menu__keep-camera")
      expect(checkbox["aria-checked"]).to eq("true")
      checkbox.click
      expect(checkbox["aria-checked"]).to eq("false")
    end

    # Unchecking stops the camera immediately while keeping screen share live.
    expect(page).to have_no_css(cam_tile)
    expect(page).to have_css(screen_tile)

    # Stopping screen share restores the remembered camera.
    click_button(I18n.t("js.live.video.screen_share_stop"))
    expect(page).to have_no_css(screen_tile)
    expect(page).to have_css(cam_tile, wait: 10)
  end
end
