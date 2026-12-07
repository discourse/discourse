import { tracked } from "@glimmer/tracking";
import {
  click,
  find,
  render,
  settled,
  triggerKeyEvent,
  waitUntil,
} from "@ember/test-helpers";
import { module, test } from "qunit";
import sinon from "sinon";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import { i18n } from "discourse-i18n";
import ChatComposerChannel from "discourse/plugins/chat/discourse/components/chat/composer/channel";
import ChatVoiceRecorder from "discourse/plugins/chat/discourse/components/chat-voice-recorder";
import ChatFabricators from "discourse/plugins/chat/discourse/lib/fabricators";

class FakeMediaRecorder {
  static isTypeSupported(mimeType) {
    return mimeType === "audio/webm;codecs=opus";
  }

  constructor(stream, options) {
    this.mimeType = options.mimeType;
    this.state = "inactive";
    this.stream = stream;
    FakeMediaRecorder.lastInstance = this;
  }

  start(timeslice) {
    this.state = "recording";
    this.timeslice = timeslice;
  }

  pause() {
    this.state = "paused";
  }

  resume() {
    this.state = "recording";
  }

  stop() {
    if (this.state === "inactive") {
      return;
    }

    this.state = "inactive";
    this.ondataavailable?.({
      data: new Blob([this.finalChunkContents ?? "voice"], {
        type: this.mimeType,
      }),
    });
    this.onstop?.();
  }

  emitChunk(contents) {
    this.ondataavailable?.({
      data: new Blob([contents], { type: this.mimeType }),
    });
  }
}

class FakeAudioContext {
  constructor() {
    this.close = sinon.stub().resolves();
    FakeAudioContext.lastInstance = this;
  }

  createAnalyser() {
    this.analyser = {
      fftSize: 256,
      getByteTimeDomainData(buffer) {
        buffer.forEach((_, index) => {
          buffer[index] = index % 4 === 0 ? 192 : 128;
        });
      },
    };
    return this.analyser;
  }

  createMediaStreamSource() {
    return { connect: sinon.stub(), disconnect: sinon.stub() };
  }

  resume() {
    return Promise.resolve();
  }
}

module("Component | ChatVoiceRecorder", function (hooks) {
  setupRenderingTest(hooks);

  hooks.beforeEach(function () {
    this.originalMediaDevices = Object.getOwnPropertyDescriptor(
      navigator,
      "mediaDevices"
    );
    this.originalMediaRecorder = Object.getOwnPropertyDescriptor(
      window,
      "MediaRecorder"
    );
    this.originalAudioContext = Object.getOwnPropertyDescriptor(
      window,
      "AudioContext"
    );

    this.track = { stop: sinon.stub() };
    this.stream = {
      getTracks: () => [this.track],
      getAudioTracks: () => [this.track],
    };
    this.getUserMedia = sinon.stub().resolves(this.stream);
    Object.defineProperty(navigator, "mediaDevices", {
      configurable: true,
      value: { getUserMedia: this.getUserMedia },
    });
    Object.defineProperty(window, "MediaRecorder", {
      configurable: true,
      value: FakeMediaRecorder,
    });
    Object.defineProperty(window, "AudioContext", {
      configurable: true,
      value: FakeAudioContext,
    });

    this.siteSettings.chat_voice_recording_enabled = true;
    this.siteSettings.authorized_extensions = "weba|m4a|ogg";
    FakeAudioContext.lastInstance = undefined;
    FakeMediaRecorder.lastInstance = undefined;
    this.onRecordingReady = sinon.stub();
    this.sendEnabled = tracked(false);
    this.draft = tracked({ editing: false });
  });

  hooks.afterEach(function () {
    if (this.originalMediaDevices) {
      Object.defineProperty(
        navigator,
        "mediaDevices",
        this.originalMediaDevices
      );
    } else {
      delete navigator.mediaDevices;
    }

    if (this.originalMediaRecorder) {
      Object.defineProperty(
        window,
        "MediaRecorder",
        this.originalMediaRecorder
      );
    } else {
      delete window.MediaRecorder;
    }

    if (this.originalAudioContext) {
      Object.defineProperty(window, "AudioContext", this.originalAudioContext);
    } else {
      delete window.AudioContext;
    }
  });

  async function renderRecorder(context) {
    await render(
      <template>
        <ChatVoiceRecorder
          @canAttachUploads={{true}}
          @draft={{context.draft.value}}
          @onRecordingReady={{context.onRecordingReady}}
          @sendEnabled={{context.sendEnabled.value}}
        >
          <span class="send-button">Send</span>
        </ChatVoiceRecorder>
      </template>
    );
  }

  test("shows the recorder only when the site setting and a compatible format are available", async function (assert) {
    this.siteSettings.chat_voice_recording_enabled = false;

    await renderRecorder(this);

    assert
      .dom(".chat-voice-recorder")
      .doesNotExist("the recorder is disabled by default");
    assert.dom(".send-button").exists("the send control is preserved");
  });

  test("starts and finishes a recording", async function (assert) {
    await renderRecorder(this);

    await click(".chat-voice-recorder__start");

    assert.true(this.getUserMedia.calledOnce, "microphone access is requested");
    assert
      .dom(".chat-voice-recorder.is-active")
      .exists("the active recording surface is shown");
    assert
      .dom(".chat-voice-recorder__duration")
      .hasText("0:00", "the elapsed time starts at zero");
    assert.strictEqual(
      FakeMediaRecorder.lastInstance.timeslice,
      1000,
      "the recorder emits bounded chunks"
    );

    this.sendEnabled.value = true;
    await settled();
    assert
      .dom(".chat-voice-recorder.is-active")
      .exists("typing while recording does not hide the recording controls");

    await click(".chat-voice-recorder__finish");

    assert.true(
      this.onRecordingReady.calledOnce,
      "the recording is handed to the uploader"
    );
    const file = this.onRecordingReady.firstCall.args[0];
    assert.true(file instanceof File, "the recording is packaged as a file");
    assert.true(
      file.name.endsWith(".weba"),
      "the filename matches the WebM audio container"
    );
    assert.strictEqual(
      file.type,
      "audio/webm;codecs=opus",
      "the MIME type is preserved"
    );
    const metadata = this.onRecordingReady.firstCall.args[1];
    assert.strictEqual(
      metadata.audio_waveform_version,
      1,
      "the waveform format is versioned"
    );
    assert.true(metadata.audio_duration_ms > 0, "the duration is captured");
    assert.strictEqual(
      window.atob(metadata.audio_waveform).length,
      40,
      "a bounded waveform is captured"
    );
    assert.true(this.track.stop.calledOnce, "the microphone track is released");
  });

  test("pausing freezes the live waveform and excludes paused time from the recording", async function (assert) {
    const player = document.createElement("audio");
    const pause = sinon.stub(player, "pause");
    this.owner
      .lookup("service:media-playback-coordinator")
      .registerPlay(player);
    const clock = performance.now.bind(performance);
    let offset = 0;
    sinon.stub(performance, "now").callsFake(() => clock() + offset);
    await renderRecorder(this);
    await click(".chat-voice-recorder__start");
    assert.dom(".chat-voice-recorder__waveform path").hasAttribute("d", /M/);
    assert.true(pause.calledOnce, "starting capture pauses playing media");
    const path = find(".chat-voice-recorder__waveform path");
    const analyser = FakeAudioContext.lastInstance.analyser;
    const samples = sinon
      .stub(analyser, "getByteTimeDomainData")
      .callsFake((buffer) => buffer.fill(128));
    await waitUntil(() => path.getAttribute("d").endsWith("v1"));
    offset = 2000;
    await click(".chat-voice-recorder__pause");
    assert.strictEqual(FakeMediaRecorder.lastInstance.state, "paused");
    assert.false(this.track.enabled);
    assert.dom(".chat-voice-recorder__duration").hasText("0:02");
    const pausedWaveform = path.getAttribute("d");
    const sampleCount = samples.callCount;
    await new Promise((resolve) => setTimeout(resolve, 100));
    assert.strictEqual(path.getAttribute("d"), pausedWaveform);
    assert.strictEqual(samples.callCount, sampleCount);
    offset += 30000;
    await click(".chat-voice-recorder__pause");
    assert.true(pause.calledTwice, "resuming capture pauses playing media");
    assert.true(this.track.enabled);
    assert.strictEqual(FakeMediaRecorder.lastInstance.state, "recording");
    offset += 1000;
    await click(".chat-voice-recorder__pause");
    await click(".chat-voice-recorder__finish");
    const duration = this.onRecordingReady.firstCall.args[1].audio_duration_ms;
    assert.true(duration >= 3000);
    assert.true(duration < 5000);
  });

  test("editing a previous chat message cancels its pending microphone request", async function (assert) {
    const fabricators = new ChatFabricators(this.owner);
    const channel = fabricators.channel();
    channel.resetDraft(this.currentUser);
    const message = fabricators.message({
      channel,
      message: "Previous message",
      user: this.currentUser,
    });
    channel.messagesManager.addMessages([message]);
    pretender.get("/chat/emojis.json", () => response({}));
    pretender.get("/emojis.json", () => response({}));
    pretender.post(`/chat/api/channels/${channel.id}/drafts`, () =>
      response({})
    );
    const { promise, resolve } = Promise.withResolvers();
    this.getUserMedia.returns(promise);
    const dropZone = document.body;

    await render(
      <template>
        <ChatComposerChannel
          @channel={{channel}}
          @uploadDropZone={{dropZone}}
        />
      </template>
    );
    await click(".chat-voice-recorder__start");
    await triggerKeyEvent(".chat-composer__input", "keydown", "ArrowUp");
    assert.strictEqual(channel.draft, message);
    resolve(this.stream);
    await settled();
    assert.true(this.track.stop.calledOnce);
    assert.strictEqual(FakeMediaRecorder.lastInstance, undefined);
    assert.strictEqual(message.uploads.length, 0);
  });

  test("changing drafts discards pending and active recordings", async function (assert) {
    let grantPermission;
    this.getUserMedia
      .onFirstCall()
      .returns(new Promise((resolve) => (grantPermission = resolve)));
    await renderRecorder(this);
    await click(".chat-voice-recorder__start");
    this.draft.value = {};
    await settled();
    grantPermission(this.stream);
    await settled();
    assert.true(this.track.stop.calledOnce);
    assert.strictEqual(FakeMediaRecorder.lastInstance, undefined);

    await click(".chat-voice-recorder__start");
    this.draft.value = {};
    await settled();
    assert.true(this.track.stop.calledTwice);
    assert.strictEqual(FakeMediaRecorder.lastInstance.state, "inactive");
    assert.false(this.onRecordingReady.called);
  });

  test("can cancel while microphone permission is pending", async function (assert) {
    let resolvePermission;
    this.getUserMedia = sinon.stub().returns(
      new Promise((resolve) => {
        resolvePermission = resolve;
      })
    );
    Object.defineProperty(navigator, "mediaDevices", {
      configurable: true,
      value: { getUserMedia: this.getUserMedia },
    });

    await renderRecorder(this);
    await click(".chat-voice-recorder__start");

    assert
      .dom(".chat-voice-recorder__start")
      .hasAttribute("aria-label", "Discard recording");

    await click(".chat-voice-recorder__start");
    resolvePermission(this.stream);
    await settled();

    assert.true(this.track.stop.calledOnce, "a late stream is released");
    assert
      .dom(".chat-voice-recorder__start")
      .hasAttribute("aria-label", "Record a voice message");
  });

  test("cleans up when recording cannot start", async function (assert) {
    const startStub = sinon
      .stub(FakeMediaRecorder.prototype, "start")
      .throws(new Error("Capture failed"));

    await renderRecorder(this);
    await click(".chat-voice-recorder__start");

    assert.true(this.track.stop.calledOnce, "the microphone track is released");
    assert.true(
      FakeAudioContext.lastInstance.close.calledOnce,
      "the waveform context is closed"
    );
    assert
      .dom(".chat-voice-recorder__start")
      .hasAttribute(
        "aria-label",
        "Record a voice message",
        "the recorder returns to its idle state"
      );

    startStub.restore();
  });

  test("cleans up when the recording format changes while permission is pending", async function (assert) {
    let resolvePermission;
    this.getUserMedia = sinon.stub().returns(
      new Promise((resolve) => {
        resolvePermission = resolve;
      })
    );
    Object.defineProperty(navigator, "mediaDevices", {
      configurable: true,
      value: { getUserMedia: this.getUserMedia },
    });

    await renderRecorder(this);
    await click(".chat-voice-recorder__start");

    this.siteSettings.authorized_extensions = "mp3";
    resolvePermission(this.stream);
    await settled();

    assert.true(this.track.stop.calledOnce, "the microphone track is released");
    assert.true(
      FakeAudioContext.lastInstance.close.calledOnce,
      "the waveform context is closed"
    );
  });

  test("ignores a stale permission request after starting another", async function (assert) {
    let rejectFirstPermission;
    let resolveSecondPermission;
    this.getUserMedia = sinon.stub();
    this.getUserMedia.onFirstCall().returns(
      new Promise((_, reject) => {
        rejectFirstPermission = reject;
      })
    );
    this.getUserMedia.onSecondCall().returns(
      new Promise((resolve) => {
        resolveSecondPermission = resolve;
      })
    );
    Object.defineProperty(navigator, "mediaDevices", {
      configurable: true,
      value: { getUserMedia: this.getUserMedia },
    });

    await renderRecorder(this);
    await click(".chat-voice-recorder__start");
    await click(".chat-voice-recorder__start");
    await click(".chat-voice-recorder__start");

    const error = new Error("Denied");
    error.name = "NotAllowedError";
    rejectFirstPermission(error);
    await settled();

    assert
      .dom(".chat-voice-recorder__start")
      .hasAttribute(
        "aria-label",
        "Discard recording",
        "the second permission request remains pending"
      );

    resolveSecondPermission(this.stream);
    await settled();

    assert
      .dom(".chat-voice-recorder.is-active")
      .exists("the second permission request starts recording");
  });

  test("stops when the attachment size limit is reached", async function (assert) {
    this.siteSettings.max_attachment_size_kb = 0.02;

    await renderRecorder(this);
    await click(".chat-voice-recorder__start");

    FakeMediaRecorder.lastInstance.emitChunk("recorded-voice");
    await settled();

    assert.true(
      this.onRecordingReady.calledOnce,
      "the bounded recording is handed to the uploader"
    );
    assert.true(
      this.onRecordingReady.firstCall.args[0].size <=
        this.siteSettings.max_attachment_size_kb * 1024,
      "the finalized file stays within the attachment limit"
    );
    assert
      .dom(".chat-voice-recorder.is-active")
      .doesNotExist("recording stops at the upload boundary");
  });

  test("rejects a finalized recording exactly at the direct-upload limit", async function (assert) {
    this.siteSettings.max_attachment_size_kb = 1;
    await renderRecorder(this);
    await click(".chat-voice-recorder__start");
    FakeMediaRecorder.lastInstance.finalChunkContents = "x".repeat(1024);
    await click(".chat-voice-recorder__finish");
    assert.false(this.onRecordingReady.called);
  });

  test("reports an uploader handoff failure", async function (assert) {
    const toasts = this.owner.lookup("service:toasts");
    this.onRecordingReady.rejects(new Error("Upload unavailable"));

    await renderRecorder(this);
    await click(".chat-voice-recorder__start");
    await click(".chat-voice-recorder__finish");

    assert.strictEqual(
      toasts.activeToasts.at(-1)?.options.data.message,
      i18n("chat.voice_recorder.upload_failed"),
      "the failed handoff is explained"
    );
  });

  test("does not upload a container whose final chunk exceeds the limit", async function (assert) {
    const toasts = this.owner.lookup("service:toasts");
    this.siteSettings.max_attachment_size_kb = 0.02;

    await renderRecorder(this);
    await click(".chat-voice-recorder__start");

    FakeMediaRecorder.lastInstance.finalChunkContents =
      "oversized-final-container-metadata";
    FakeMediaRecorder.lastInstance.emitChunk("recorded-voice");
    await settled();

    assert.false(
      this.onRecordingReady.called,
      "a truncated audio container is never uploaded"
    );
    assert.strictEqual(
      toasts.activeToasts.at(-1)?.options.data.message,
      i18n("chat.voice_recorder.maximum_size_exceeded")
    );
  });

  test("switches from microphone to send when the composer has content", async function (assert) {
    await renderRecorder(this);

    assert
      .dom(".chat-voice-recorder__start")
      .exists("the empty composer offers voice recording");
    assert.dom(".send-button").doesNotExist();

    this.sendEnabled.value = true;
    await settled();

    assert.dom(".chat-voice-recorder").doesNotExist();
    assert
      .dom(".send-button")
      .exists("the send action replaces the microphone");
  });

  test("discards a recording without uploading it", async function (assert) {
    await renderRecorder(this);

    await click(".chat-voice-recorder__start");
    await click(".chat-voice-recorder__cancel");

    assert.false(
      this.onRecordingReady.called,
      "discarded audio is not uploaded"
    );
    assert.true(this.track.stop.calledOnce, "the microphone track is released");
    assert
      .dom(".chat-voice-recorder.is-active")
      .doesNotExist("the composer returns to its idle state");
  });

  test("keeps the microphone visible when an insecure origin blocks capture", async function (assert) {
    const originalSecureContext = Object.getOwnPropertyDescriptor(
      window,
      "isSecureContext"
    );
    const toasts = this.owner.lookup("service:toasts");

    Object.defineProperty(navigator, "mediaDevices", {
      configurable: true,
      value: undefined,
    });
    Object.defineProperty(window, "isSecureContext", {
      configurable: true,
      value: false,
    });

    try {
      await renderRecorder(this);

      assert
        .dom(".chat-voice-recorder__start")
        .exists("the primary recording action remains visible");

      await click(".chat-voice-recorder__start");

      assert.strictEqual(
        toasts.activeToasts.at(-1)?.options.data.message,
        i18n("chat.voice_recorder.secure_connection_required"),
        "the user is told how to make recording available"
      );
    } finally {
      if (originalSecureContext) {
        Object.defineProperty(window, "isSecureContext", originalSecureContext);
      } else {
        delete window.isSecureContext;
      }
    }
  });

  test("preserves the send control when no authorized recording format is available", async function (assert) {
    this.siteSettings.authorized_extensions = "mp3";

    await renderRecorder(this);

    assert
      .dom(".chat-voice-recorder")
      .doesNotExist("the recorder is not offered for an unusable format");
    assert.dom(".send-button").exists("the send control is preserved");
  });
});
