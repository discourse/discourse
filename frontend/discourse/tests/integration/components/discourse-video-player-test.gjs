import { click, render, settled } from "@ember/test-helpers";
import { module, test } from "qunit";
import DiscourseVideoPlayer from "discourse/components/discourse-video-player";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import { publishToMessageBus } from "discourse/tests/helpers/qunit-helpers";

module("Integration | Component | discourse-video-player", function (hooks) {
  setupRenderingTest(hooks);

  test("shows live processing card and hot-swaps to ready poster on MessageBus update", async function (assert) {
    this.asset = {
      token: "tok_live_1",
      state: "processing",
      progress_percent: 35,
      width: 1920,
      height: 1080,
      duration_ms: 15_000,
    };

    await render(
      <template><DiscourseVideoPlayer @asset={{this.asset}} /></template>
    );

    assert.dom(".discourse-video-player.is-processing").exists();
    assert.dom(".discourse-video-player__status-text").includesText("35%");

    await publishToMessageBus("/video-assets/tok_live_1", {
      token: "tok_live_1",
      state: "ready",
      progress_percent: 100,
      manifest_url: "https://cdn.example.com/videos/tok_live_1/master.m3u8",
      poster_url: "https://cdn.example.com/videos/tok_live_1/poster.jpg",
      renditions: [{ height: 1080 }, { height: 720 }],
    });
    await settled();

    assert.dom(".discourse-video-player.is-processing").doesNotExist();
    assert.dom(".discourse-video-player__poster-button").exists();
    assert.dom(".discourse-video-player__meta-badges").includesText("1080p");
    assert.dom(".discourse-video-player__meta-badges").includesText("0:15");
  });

  test("fetches playback descriptor on click for secure videos and shows controls", async function (assert) {
    let playbackRequested = false;
    pretender.post("/videos/tok_sec_1/playback", () => {
      playbackRequested = true;
      return response({
        token: "tok_sec_1",
        state: "ready",
        auth_mode: "manifest_rewriter",
        manifest_url: "/videos/tok_sec_1/local-media/fallback.mp4?pt=abc",
        fallback_mp4_url: "/videos/tok_sec_1/local-media/fallback.mp4?pt=abc",
        duration_ms: 20_000,
        width: 1280,
        height: 720,
        has_audio: false,
        tracks: [],
      });
    });

    this.asset = {
      token: "tok_sec_1",
      state: "ready",
      secure: true,
      width: 1280,
      height: 720,
      duration_ms: 20_000,
      has_audio: false,
    };

    await render(
      <template><DiscourseVideoPlayer @asset={{this.asset}} /></template>
    );

    assert.dom("video").doesNotExist("lazy before click");

    await click(".discourse-video-player__poster-button");

    assert.true(playbackRequested, "POST /videos/:token/playback called");
    assert.dom("video.discourse-video-player__video").exists();
    assert.dom(".discourse-video-player__speed").exists();
    assert
      .dom(".discourse-video-player__loop-btn")
      .exists("silent short clip exposes loop/GIF toggle");
  });

  test("renders failed error state", async function (assert) {
    this.asset = {
      token: "tok_fail_1",
      state: "failed",
      error_code: "duration_exceeded",
    };

    await render(
      <template><DiscourseVideoPlayer @asset={{this.asset}} /></template>
    );

    assert.dom(".discourse-video-player.is-failed").exists();
    assert.dom(".discourse-video-player__error-card").exists();
  });

  test("renders compact mode without toolbar for Chat", async function (assert) {
    this.asset = {
      token: "tok_chat_1",
      state: "ready",
      manifest_url: "https://cdn.example.com/clip.mp4",
      width: 640,
      height: 360,
    };

    await render(
      <template>
        <DiscourseVideoPlayer @asset={{this.asset}} @compact={{true}} />
      </template>
    );

    assert.dom(".discourse-video-player--compact").exists();
    await click(".discourse-video-player__poster-button");
    assert.dom("video.discourse-video-player__video").exists();
    assert.dom(".discourse-video-player__toolbar").doesNotExist();
  });
});
