import { click, render, settled } from "@ember/test-helpers";
import { module, test } from "qunit";
import DiscourseVideoPlayer from "discourse/components/discourse-video-player";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import { publishToMessageBus } from "discourse/tests/helpers/qunit-helpers";
import { i18n } from "discourse-i18n";

module("Integration | Component | DiscourseVideoPlayer", function (hooks) {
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

    assert.dom(".discourse-video-player.--compact").exists();
    await click(".discourse-video-player__poster-button");
    assert.dom("video.discourse-video-player__video").exists();
    assert.dom(".discourse-video-player__toolbar").doesNotExist();
  });

  test("reports the progress it hears about to its owner", async function (assert) {
    const asset = { token: "tok_live_2", state: "queued", progress_percent: 0 };
    let reported;
    const onAssetUpdate = (update) => (reported = update);

    await render(
      <template>
        <DiscourseVideoPlayer
          @asset={{asset}}
          @onAssetUpdate={{onAssetUpdate}}
        />
      </template>
    );
    await publishToMessageBus("/video-assets/tok_live_2", {
      state: "processing",
      progress_percent: 60,
      duration_ms: null,
    });

    assert.deepEqual(
      reported,
      { state: "processing", progress_percent: 60 },
      "the update is passed on without the values the server left empty"
    );
  });

  test("plays the original while a streaming version is being prepared", async function (assert) {
    const asset = {
      token: "tok_orig_1",
      state: "processing",
      progress_percent: 40,
      original_playable: true,
    };

    await render(
      <template>
        <DiscourseVideoPlayer
          @asset={{asset}}
          @fallbackUrl="/uploads/default/original/1X/abc.mp4"
        />
      </template>
    );

    assert
      .dom(".discourse-video-player__processing-notice")
      .includesText("40%", "progress is shown next to the playable video");

    await click(".discourse-video-player__poster-button");

    assert
      .dom("video.discourse-video-player__video")
      .hasAttribute(
        "src",
        "/uploads/default/original/1X/abc.mp4",
        "the uploaded file is played"
      );
  });

  test("waits for a video its provider hosts, which has no original to play", async function (assert) {
    const asset = {
      token: "tok_hosted_1",
      state: "processing",
      progress_percent: 40,
      original_playable: false,
    };

    await render(
      <template>
        <DiscourseVideoPlayer
          @asset={{asset}}
          @fallbackUrl="/uploads/short-url/abc.mp4"
        />
      </template>
    );

    assert
      .dom(".discourse-video-player__status-card")
      .exists("the processing card is shown");
    assert
      .dom(".discourse-video-player__poster-button")
      .doesNotExist("there is nothing to play yet");
  });

  test("still plays the original when processing failed", async function (assert) {
    const asset = {
      token: "tok_fail_2",
      state: "failed",
      original_playable: true,
    };

    await render(
      <template>
        <DiscourseVideoPlayer
          @asset={{asset}}
          @fallbackUrl="/uploads/default/original/1X/abc.mp4"
        />
      </template>
    );

    assert
      .dom(".discourse-video-player__poster-button")
      .exists("the video can be played");
    assert
      .dom(".discourse-video-player__error-card")
      .doesNotExist("no failure is shown");
  });

  test("shows why a video could not be started", async function (assert) {
    pretender.post("/videos/tok_sec_2/playback", () =>
      response(403, { errors: ["You are not permitted to view this."] })
    );
    const asset = { token: "tok_sec_2", state: "ready", secure: true };

    await render(
      <template><DiscourseVideoPlayer @asset={{asset}} /></template>
    );
    await click(".discourse-video-player__poster-button");

    assert
      .dom(".discourse-video-player__playback-error")
      .hasText(
        "You are not permitted to view this.",
        "the server's reason is shown"
      );
    assert
      .dom(".discourse-video-player__poster-button")
      .exists("the video can be tried again");
  });

  test("explains a failure the server gave no reason for", async function (assert) {
    pretender.post("/videos/tok_sec_3/playback", () => response(404, {}));
    const asset = { token: "tok_sec_3", state: "ready", secure: true };

    await render(
      <template><DiscourseVideoPlayer @asset={{asset}} /></template>
    );
    await click(".discourse-video-player__poster-button");

    assert
      .dom(".discourse-video-player__playback-error")
      .hasText(
        i18n("video_platform.playback_error"),
        "a readable message replaces the status code"
      );
  });

  test("starts the video that a link to its post asks for", async function (assert) {
    const asset = {
      token: "tok_link_1",
      state: "ready",
      manifest_url: "https://cdn.example.com/clip.mp4",
    };
    const first = { topicId: 7, postNumber: 3, video: 1 };
    const second = { topicId: 7, postNumber: 3, video: 2 };
    this.owner
      .lookup("service:video-playback-coordinator")
      .followLink({ ...second, seconds: 83 });

    await render(
      <template>
        <DiscourseVideoPlayer
          class="first-video"
          @asset={{asset}}
          @placeInPost={{first}}
        />
        <DiscourseVideoPlayer
          class="second-video"
          @asset={{asset}}
          @placeInPost={{second}}
        />
      </template>
    );

    assert
      .dom(".second-video video")
      .isFocused("the linked video is loaded without a click and focused");
    assert
      .dom(".first-video .discourse-video-player__poster-button")
      .exists("the post's other video waits for one");
  });

  test("starts a video that is already shown when a link to it is followed", async function (assert) {
    const asset = {
      token: "tok_link_2",
      state: "ready",
      manifest_url: "https://cdn.example.com/clip.mp4",
    };
    const place = { topicId: 7, postNumber: 3, video: 1 };

    await render(
      <template>
        <DiscourseVideoPlayer @asset={{asset}} @placeInPost={{place}} />
      </template>
    );

    assert.dom("video").doesNotExist("the video waits for a click");

    this.owner
      .lookup("service:video-playback-coordinator")
      .followLink({ ...place, seconds: 83 });
    await settled();

    assert.dom("video").isFocused("the linked video is loaded and focused");
  });

  test("gives a link to its post at the time being played", async function (assert) {
    const asset = {
      token: "tok_link_3",
      state: "ready",
      manifest_url: "https://cdn.example.com/clip.mp4",
    };
    let secondsAsked = null;
    const timestampUrl = (seconds) => {
      secondsAsked = seconds;
      return "https://forum.example.com/t/a-topic/7/3?t=0";
    };

    await render(
      <template>
        <DiscourseVideoPlayer @asset={{asset}} @timestampUrl={{timestampUrl}} />
      </template>
    );
    await click(".discourse-video-player__poster-button");
    await click(".discourse-video-player__timestamp-btn");

    assert.strictEqual(
      secondsAsked,
      0,
      "the link is made by the post that shows the video"
    );
  });

  test("has its controls before playback starts", async function (assert) {
    const asset = {
      token: "tok_controls_1",
      state: "ready",
      manifest_url: "https://cdn.example.com/clip.mp4",
      storyboard_url: "https://cdn.example.com/storyboard.vtt",
    };

    await render(
      <template><DiscourseVideoPlayer @asset={{asset}} /></template>
    );

    assert.dom("video").doesNotExist("playback has not started");
    assert
      .dom(".discourse-video-player__toolbar")
      .exists("the toolbar is there, so starting playback moves nothing");
    assert
      .dom(".discourse-video-player__storyboard-bar.--pending")
      .exists("room is kept for the seek previews");
    assert
      .dom(".discourse-video-player__speed")
      .exists("a speed can be picked ahead");
    assert
      .dom(".discourse-video-player__pip-btn")
      .doesNotExist("what needs a playing video is left out");
  });

  test("labels playback speeds with a translatable string", async function (assert) {
    const asset = {
      token: "tok_speed_1",
      state: "ready",
      manifest_url: "https://cdn.example.com/clip.mp4",
    };

    await render(
      <template><DiscourseVideoPlayer @asset={{asset}} /></template>
    );
    await click(".discourse-video-player__poster-button");

    assert
      .dom(".discourse-video-player__speed option:checked")
      .hasText("1×", "the current speed is selected");
  });
});
