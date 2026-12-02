import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import Service from "@ember/service";
import { render, settled } from "@ember/test-helpers";
import { module, test } from "qunit";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import LiveVoiceCanvas from "discourse/plugins/live/discourse/components/live/voice-canvas";

class LiveWebrtcStub extends Service {
  @tracked localStream = null;
  @tracked remoteStreams = [];
  @tracked remoteScreenAudioStreams = [];
  @tracked activeRemoteScreenAudioStreams = null;
  @tracked remoteStreamsRevision = 0;
  attachCalls = [];
  detachCalls = [];

  @action
  attachStream(stream, element) {
    if (typeof MediaStream !== "undefined" && stream instanceof MediaStream) {
      element.srcObject = stream;
    }
    this.attachCalls.push({ stream, element });
  }

  @action
  detachStream(stream, element) {
    if (element.srcObject === stream) {
      element.srcObject = null;
    }
    this.detachCalls.push({ stream, element });
  }
}

module("Integration | Component | live/voice-canvas", function (hooks) {
  setupRenderingTest(hooks);

  hooks.beforeEach(function () {
    this.owner.unregister("service:live-webrtc");
    this.owner.register("service:live-webrtc", LiveWebrtcStub);
    this.liveWebrtc = this.owner.lookup("service:live-webrtc");
  });

  test("re-attaches a remote stream when the object changes but the id stays the same", async function (assert) {
    const firstStream = { id: "peer-stream" };
    const secondStream = { id: "peer-stream" };

    this.liveWebrtc.remoteStreams = [firstStream];

    await render(<template><LiveVoiceCanvas /></template>);

    assert.strictEqual(this.liveWebrtc.attachCalls.length, 1);
    assert.strictEqual(this.liveWebrtc.attachCalls[0].stream, firstStream);

    const element = this.liveWebrtc.attachCalls[0].element;

    this.liveWebrtc.remoteStreams = [secondStream];
    await settled();

    assert.strictEqual(this.liveWebrtc.attachCalls.length, 2);
    assert.strictEqual(this.liveWebrtc.attachCalls[1].stream, secondStream);
    assert.strictEqual(this.liveWebrtc.attachCalls[1].element, element);
  });

  test("renders a dedicated sink for each remote screen audio stream", async function (assert) {
    const voiceStream = { id: "voice-stream" };
    const screenAudioStream = { id: "screen-audio-stream" };

    this.liveWebrtc.remoteStreams = [voiceStream];

    await render(<template><LiveVoiceCanvas /></template>);

    assert.strictEqual(this.liveWebrtc.attachCalls.length, 1);

    this.liveWebrtc.remoteScreenAudioStreams = [screenAudioStream];
    await settled();

    assert.strictEqual(this.liveWebrtc.attachCalls.length, 2);
    assert.strictEqual(
      this.liveWebrtc.attachCalls[1].stream,
      screenAudioStream
    );
    assert
      .dom(".live-voice-canvas audio")
      .exists({ count: 2 }, "keeps the live sink alongside the screen sink");
  });

  test("omits localStream audio element, prefers activeRemoteScreenAudioStreams, and detaches removed streams", async function (assert) {
    const localStream = { id: "local-stream" };
    const voiceStream = { id: "voice-stream" };
    const idleScreenAudio = { id: "idle-screen-audio" };
    const activeScreenAudio = new MediaStream();

    this.liveWebrtc.localStream = localStream;
    this.liveWebrtc.remoteStreams = [voiceStream];
    this.liveWebrtc.remoteScreenAudioStreams = [idleScreenAudio];
    this.liveWebrtc.activeRemoteScreenAudioStreams = [];

    await render(<template><LiveVoiceCanvas /></template>);

    assert
      .dom(".live-voice-canvas audio")
      .exists(
        { count: 1 },
        "renders only remote voice when no active screen audio exists"
      );
    assert.false(
      this.liveWebrtc.attachCalls.some((call) => call.stream === localStream),
      "never attaches localStream to an audio element"
    );

    this.liveWebrtc.activeRemoteScreenAudioStreams = [activeScreenAudio];
    await settled();

    const voiceAttachCountBeforeRevision = this.liveWebrtc.attachCalls.length;
    const detachCountBeforeRevision = this.liveWebrtc.detachCalls.length;
    this.liveWebrtc.remoteStreamsRevision++;
    await settled();

    assert.strictEqual(
      this.liveWebrtc.attachCalls.length,
      voiceAttachCountBeforeRevision + 2,
      "re-runs attachStream when remoteStreamsRevision increments"
    );
    assert.strictEqual(
      this.liveWebrtc.detachCalls.length,
      detachCountBeforeRevision,
      "does not detach unchanged streams when remoteStreamsRevision increments"
    );

    assert
      .dom(".live-voice-canvas__screen-audio")
      .exists({ count: 1 }, "renders activeRemoteScreenAudioStreams");
    assert.strictEqual(
      this.liveWebrtc.attachCalls.at(-1).stream,
      activeScreenAudio
    );

    const screenEl = this.liveWebrtc.attachCalls.at(-1).element;
    this.liveWebrtc.activeRemoteScreenAudioStreams = [];
    await settled();

    assert.true(
      this.liveWebrtc.detachCalls.some(
        (call) => call.stream === activeScreenAudio && call.element === screenEl
      ),
      "detaches removed stream before element teardown"
    );
    assert.strictEqual(
      screenEl.srcObject,
      null,
      "clears srcObject when stream is detached"
    );
  });
});
