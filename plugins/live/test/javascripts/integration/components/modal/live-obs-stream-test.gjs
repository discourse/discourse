import { tracked } from "@glimmer/tracking";
import Service from "@ember/service";
import { click, render, settled } from "@ember/test-helpers";
import { module, test } from "qunit";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import { i18n } from "discourse-i18n";
import LiveObsStreamModal from "discourse/plugins/live/discourse/components/modal/live-obs-stream";

class FakeLiveWebrtc extends Service {
  @tracked obsIngress = null;
  startCalls = 0;
  stopCalls = 0;
  nextIngress = {
    roomId: 1,
    ingressId: "IN_1",
    protocol: "whip",
    url: "https://whip.example.com/w",
    streamKey: "sk_secret_token",
    transcoding: false,
    connected: false,
  };

  isObsActiveIn(roomId) {
    return Number(this.obsIngress?.roomId) === Number(roomId);
  }

  async startObsIngress() {
    this.startCalls++;
    this.obsIngress = { ...this.nextIngress };
    return this.obsIngress;
  }

  async stopObsIngress() {
    this.stopCalls++;
    this.obsIngress = null;
  }
}

module("Integration | Component | LiveObsStreamModal", function (hooks) {
  setupRenderingTest(hooks);

  hooks.beforeEach(function () {
    this.owner.register("service:live-webrtc", FakeLiveWebrtc);
    this.liveWebrtc = this.owner.lookup("service:live-webrtc");
    this.model = { room: { id: 1, name: "General" } };
  });

  test("provisions WHIP credentials, masks and reveals secret, and reflects live status", async function (assert) {
    let closed = 0;
    const closeModal = () => closed++;
    const model = this.model;

    await render(
      <template>
        <LiveObsStreamModal
          @closeModal={{closeModal}}
          @inline={{true}}
          @model={{model}}
        />
      </template>
    );

    assert.strictEqual(this.liveWebrtc.startCalls, 1, "provisions on open");
    assert.dom("#live-obs-server-url").hasValue("https://whip.example.com/w");
    assert.dom("#live-obs-stream-key").hasAttribute("type", "password");
    assert.dom("#live-obs-stream-key").hasValue("sk_secret_token");
    assert
      .dom(".live-obs-stream-modal__status")
      .hasText(i18n("live.obs.status_waiting"));
    assert.dom(".live-obs-stream-modal__protocol").hasText("WHIP");
    assert
      .dom("label[for='live-obs-stream-key']")
      .hasText(i18n("live.obs.bearer_token"));

    await click(".live-obs-stream-modal__toggle-key");
    assert.dom("#live-obs-stream-key").hasAttribute("type", "text");

    this.liveWebrtc.obsIngress = {
      ...this.liveWebrtc.obsIngress,
      connected: true,
    };
    await settled();

    assert
      .dom(".live-obs-stream-modal__status")
      .hasText(i18n("live.obs.status_live"));

    await click(".live-obs-stream-modal__close");
    assert.strictEqual(closed, 1, "closes modal");
    assert.strictEqual(
      this.liveWebrtc.stopCalls,
      0,
      "does not stop active ingress on Close"
    );
  });

  test("renders RTMP stream key label and stops ingress on Stop button", async function (assert) {
    let closed = 0;
    const closeModal = () => closed++;
    const model = this.model;
    this.liveWebrtc.nextIngress = {
      ...this.liveWebrtc.nextIngress,
      protocol: "rtmp",
      url: "rtmp://ingress.example.com/live",
      streamKey: "rtmp_key_123",
      connected: true,
    };

    await render(
      <template>
        <LiveObsStreamModal
          @closeModal={{closeModal}}
          @inline={{true}}
          @model={{model}}
        />
      </template>
    );

    assert.dom(".live-obs-stream-modal__protocol").hasText("RTMP");
    assert
      .dom("label[for='live-obs-stream-key']")
      .hasText(i18n("live.obs.stream_key"));

    await click(".live-obs-stream-modal__stop");
    assert.strictEqual(this.liveWebrtc.stopCalls, 1, "stops ingress");
    assert.strictEqual(closed, 1, "closes modal after stopping");
  });

  test("keeps modal open and live state when stopping fails", async function (assert) {
    let closed = 0;
    const closeModal = () => closed++;
    const model = this.model;
    this.liveWebrtc.nextIngress = {
      ...this.liveWebrtc.nextIngress,
      connected: true,
    };
    this.liveWebrtc.stopObsIngress = async () => {
      this.liveWebrtc.stopCalls++;
      throw {
        jqXHR: {
          responseJSON: {
            errors: [
              "Could not stop the OBS stream on the server. Stop streaming directly in OBS Studio to disconnect immediately.",
            ],
          },
        },
      };
    };

    await render(
      <template>
        <LiveObsStreamModal
          @closeModal={{closeModal}}
          @inline={{true}}
          @model={{model}}
        />
      </template>
    );

    await click(".live-obs-stream-modal__stop");
    assert.strictEqual(this.liveWebrtc.stopCalls, 1, "attempted stop");
    assert.strictEqual(closed, 0, "keeps modal open");
    assert.dom(".live-obs-stream-modal__error").exists("shows error alert");
    assert
      .dom(".live-obs-stream-modal__error")
      .includesText("Stop streaming directly in OBS Studio");
    assert
      .dom(".live-obs-stream-modal__retry")
      .doesNotExist("hides provision retry button while ingress is active");
    assert
      .dom(".live-obs-stream-modal__status")
      .hasText(i18n("live.obs.status_live"));
    assert
      .dom(".live-obs-stream-modal__stop")
      .exists("keeps stop button visible");
    assert.strictEqual(
      this.liveWebrtc.obsIngress?.ingressId,
      "IN_1",
      "preserves active obsIngress"
    );
  });

  test("shows WHIP passthrough encoding instructions on the Encoding instructions tab", async function (assert) {
    const model = this.model;

    await render(
      <template>
        <LiveObsStreamModal @inline={{true}} @model={{model}} />
      </template>
    );

    assert
      .dom('[role="tab"][data-d-tab="connection"]')
      .hasAttribute("aria-selected", "true", "Connection tab starts selected");
    assert
      .dom('[role="tab"][data-d-tab="encoding"]')
      .hasAttribute("aria-selected", "false", "Encoding tab starts unselected");

    await click('[role="tab"][data-d-tab="encoding"]');

    assert
      .dom('[role="tab"][data-d-tab="encoding"]')
      .hasAttribute("aria-selected", "true", "Encoding tab becomes selected");
    assert
      .dom(".live-obs-stream-modal__status-row")
      .exists("keeps status row visible above tabs");
    assert
      .dom("#live-obs-server-url")
      .doesNotExist("hides credentials on encoding tab");
    assert
      .dom(".live-obs-stream-modal__encoding-intro")
      .hasText(i18n("live.obs.encoding.intro_whip_passthrough"));
    assert
      .dom(
        '[data-setting="resolution_fps"] .live-obs-stream-modal__setting-value'
      )
      .hasText(i18n("live.obs.encoding.resolution_fps_passthrough"));
    assert
      .dom('[data-setting="bitrate"] .live-obs-stream-modal__setting-value')
      .hasText(i18n("live.obs.encoding.bitrate_passthrough"));
    assert
      .dom('[data-setting="b_frames"] .live-obs-stream-modal__setting-value')
      .hasText(i18n("live.obs.encoding.b_frames_whip_passthrough"));
    assert
      .dom(
        '[data-setting="profile_tune"] .live-obs-stream-modal__setting-value'
      )
      .hasText(i18n("live.obs.encoding.profile_tune_whip_passthrough"));
    assert
      .dom('[data-setting="audio"] .live-obs-stream-modal__setting-value')
      .hasText(i18n("live.obs.encoding.audio_whip_passthrough"));
    assert
      .dom(".live-obs-stream-modal__encoding-note")
      .hasText(i18n("live.obs.encoding.mic_note"));

    await click('[role="tab"][data-d-tab="connection"]');
    assert
      .dom("#live-obs-server-url")
      .hasValue(
        "https://whip.example.com/w",
        "restores credentials when switching back"
      );
  });

  test("shows WHIP transcoded encoding instructions when transcoding is enabled", async function (assert) {
    const model = this.model;
    this.liveWebrtc.nextIngress = {
      ...this.liveWebrtc.nextIngress,
      protocol: "whip",
      transcoding: true,
    };

    await render(
      <template>
        <LiveObsStreamModal @inline={{true}} @model={{model}} />
      </template>
    );

    await click('[role="tab"][data-d-tab="encoding"]');

    assert
      .dom(".live-obs-stream-modal__encoding-intro")
      .hasText(i18n("live.obs.encoding.intro_whip_transcoded"));
    assert
      .dom(
        '[data-setting="resolution_fps"] .live-obs-stream-modal__setting-value'
      )
      .hasText(i18n("live.obs.encoding.resolution_fps_transcoded"));
    assert
      .dom('[data-setting="bitrate"] .live-obs-stream-modal__setting-value')
      .hasText(i18n("live.obs.encoding.bitrate_transcoded"));
    assert
      .dom('[data-setting="b_frames"] .live-obs-stream-modal__setting-value')
      .hasText(i18n("live.obs.encoding.b_frames_whip_transcoded"));
    assert
      .dom(
        '[data-setting="profile_tune"] .live-obs-stream-modal__setting-value'
      )
      .hasText(i18n("live.obs.encoding.profile_tune_whip_transcoded"));
    assert
      .dom('[data-setting="audio"] .live-obs-stream-modal__setting-value')
      .hasText(i18n("live.obs.encoding.audio_whip_transcoded"));
  });

  test("shows RTMP encoding instructions when protocol is rtmp", async function (assert) {
    const model = this.model;
    this.liveWebrtc.nextIngress = {
      ...this.liveWebrtc.nextIngress,
      protocol: "rtmp",
      url: "rtmp://ingress.example.com/live",
      streamKey: "rtmp_key_123",
      transcoding: true,
    };

    await render(
      <template>
        <LiveObsStreamModal @inline={{true}} @model={{model}} />
      </template>
    );

    await click('[role="tab"][data-d-tab="encoding"]');

    assert
      .dom(".live-obs-stream-modal__encoding-intro")
      .hasText(i18n("live.obs.encoding.intro_rtmp"));
    assert
      .dom('[data-setting="bitrate"] .live-obs-stream-modal__setting-value')
      .hasText(i18n("live.obs.encoding.bitrate_transcoded"));
    assert
      .dom('[data-setting="b_frames"] .live-obs-stream-modal__setting-value')
      .hasText(i18n("live.obs.encoding.b_frames_rtmp"));
    assert
      .dom(
        '[data-setting="profile_tune"] .live-obs-stream-modal__setting-value'
      )
      .hasText(i18n("live.obs.encoding.profile_tune_rtmp"));
    assert
      .dom('[data-setting="audio"] .live-obs-stream-modal__setting-value')
      .hasText(i18n("live.obs.encoding.audio_rtmp"));
  });
});
