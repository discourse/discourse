import { module, test } from "qunit";
import sinon from "sinon";
import AudioMonitor from "discourse/plugins/live/discourse/lib/live/audio-monitor";

function wait(ms) {
  return new Promise((resolve) => setTimeout(resolve, ms));
}

module("Live | Unit | Lib | audio-monitor", function (hooks) {
  hooks.beforeEach(function () {
    const testContext = this;

    this.originalWindowAudioContext = window.AudioContext;
    this.originalWindowWebkitAudioContext = window.webkitAudioContext;
    this.originalGlobalAudioContext = globalThis.AudioContext;
    this.originalRequestAnimationFrame = window.requestAnimationFrame;
    this.originalCancelAnimationFrame = window.cancelAnimationFrame;

    this.analyserSampleCount = 0;
    this.requestAnimationFrameCalls = 0;

    class FakeAudioContext {
      createMediaStreamSource() {
        return {
          connect(target) {
            return target;
          },
          disconnect() {},
        };
      }

      createAnalyser() {
        return {
          fftSize: 0,
          frequencyBinCount: 32,
          getByteTimeDomainData(array) {
            testContext.analyserSampleCount++;
            array.fill(140);
          },
        };
      }

      close() {
        return Promise.resolve();
      }
    }

    window.AudioContext = FakeAudioContext;
    window.webkitAudioContext = FakeAudioContext;
    globalThis.AudioContext = FakeAudioContext;
    window.requestAnimationFrame = () => {
      this.requestAnimationFrameCalls++;
      return 1;
    };
    window.cancelAnimationFrame = () => {};
  });

  hooks.afterEach(function () {
    window.AudioContext = this.originalWindowAudioContext;
    window.webkitAudioContext = this.originalWindowWebkitAudioContext;
    globalThis.AudioContext = this.originalGlobalAudioContext;
    window.requestAnimationFrame = this.originalRequestAnimationFrame;
    window.cancelAnimationFrame = this.originalCancelAnimationFrame;
  });

  test("detects quiet speech and holds through short pauses", async function (assert) {
    assert.timeout(5000);

    const testContext = this;
    this.amplitude = 0.0005;

    class FloatFakeAudioContext {
      createMediaStreamSource() {
        return {
          connect(target) {
            return target;
          },
          disconnect() {},
        };
      }

      createAnalyser() {
        return {
          fftSize: 0,
          frequencyBinCount: 32,
          getFloatTimeDomainData(array) {
            array.fill(testContext.amplitude);
          },
        };
      }

      close() {
        return Promise.resolve();
      }
    }

    window.AudioContext = FloatFakeAudioContext;
    window.webkitAudioContext = FloatFakeAudioContext;

    const speakingChanges = [];
    const monitor = new AudioMonitor({
      onSpeakingChange: (roomId, userId, speaking) => {
        speakingChanges.push(speaking);
      },
      onVoiceActivity: () => {},
    });

    const stream = {
      getAudioTracks() {
        return [{ kind: "audio" }];
      },
    };

    monitor.ensure(1, 1, stream, true);

    // Let the noise floor adapt down to near-silence.
    await wait(800);
    assert.deepEqual(speakingChanges, [], "silence never reads as speech");

    // Well below the old fixed threshold (byte RMS 8 ≈ 0.06), but far above
    // the adapted noise floor.
    this.amplitude = 0.02;
    await wait(300);
    assert.deepEqual(speakingChanges, [true], "quiet speech starts speaking");

    // A between-words pause shorter than the hangover keeps the state on.
    this.amplitude = 0.0005;
    await wait(300);
    assert.deepEqual(
      speakingChanges,
      [true],
      "short pauses don't flap the indicator"
    );

    monitor.teardown(1, 1);
    assert.deepEqual(
      speakingChanges,
      [true, false],
      "teardown clears the speaking state"
    );
  });

  test("keeps sampling voice activity when animation frames are stalled", async function (assert) {
    assert.timeout(2000);

    let voiceActivityCalls = 0;
    const monitor = new AudioMonitor({
      onSpeakingChange: () => {},
      onVoiceActivity: () => {
        voiceActivityCalls++;
      },
    });

    const stream = {
      getAudioTracks() {
        return [{ kind: "audio" }];
      },
    };

    monitor.ensure(1, 1, stream, true);
    await wait(250);
    monitor.teardown(1, 1);

    assert.true(
      voiceActivityCalls >= 2,
      "continues reporting voice activity without relying on requestAnimationFrame callbacks"
    );
    assert.strictEqual(
      this.requestAnimationFrameCalls,
      0,
      "does not depend on requestAnimationFrame for audio sampling"
    );
    assert.true(
      this.analyserSampleCount >= 2,
      "keeps polling the analyser after the initial sample"
    );
  });

  test("monitors remote speaking via synchronization sources without creating an AudioContext", function (assert) {
    const clock = sinon.useFakeTimers({
      now: Date.now(),
      toFake: ["Date", "setTimeout", "clearTimeout"],
    });

    let contextCreated = 0;
    let mediaStreamSourceCalls = 0;
    const BaseAudioContext = window.AudioContext;

    class SpyAudioContext extends BaseAudioContext {
      constructor() {
        super();
        contextCreated++;
      }

      createMediaStreamSource() {
        mediaStreamSourceCalls++;
        return super.createMediaStreamSource(...arguments);
      }
    }

    window.AudioContext = SpyAudioContext;
    window.webkitAudioContext = SpyAudioContext;
    globalThis.AudioContext = SpyAudioContext;

    let currentLevel = 0.0005;
    let timestamp = 1000;
    let rtpTimestamp = 4800;
    const speakingChanges = [];

    const monitor = new AudioMonitor({
      onSpeakingChange: (_roomId, _userId, speaking) => {
        speakingChanges.push(speaking);
      },
      onVoiceActivity: () => {},
    });

    try {
      const stream = { getAudioTracks: () => [{ kind: "audio" }] };
      const receiver = {
        getSynchronizationSources: () => [
          { audioLevel: currentLevel, timestamp, rtpTimestamp },
        ],
      };

      monitor.ensure(1, 2, stream, false, { receiver });

      assert.strictEqual(
        contextCreated,
        0,
        "does not instantiate an AudioContext for receiver-backed remote tracks"
      );
      assert.strictEqual(
        mediaStreamSourceCalls,
        0,
        "does not tap remote streams into Web Audio"
      );

      // Adapt the noise floor down to quiet ambient audio.
      for (let i = 0; i < 8; i++) {
        timestamp += 100;
        rtpTimestamp += 4800;
        clock.tick(100);
      }
      assert.deepEqual(speakingChanges, [], "silence stays non-speaking");

      currentLevel = 0.08;
      for (let i = 0; i < 3; i++) {
        timestamp += 100;
        rtpTimestamp += 4800;
        clock.tick(100);
      }
      assert.deepEqual(
        speakingChanges,
        [true],
        "detects speech from synchronization source audioLevel"
      );

      // Stop advancing source timestamps: after stale window + hangover it turns off.
      clock.tick(1200);
      assert.deepEqual(
        speakingChanges,
        [true, false],
        "drops speaking when synchronization sources stop updating"
      );

      monitor.teardown(1, 2);
    } finally {
      monitor.destroyAll();
      clock.restore();
    }
  });

  test("closes the shared AudioContext when the local monitor is torn down while receiver monitors stay active", function (assert) {
    const clock = sinon.useFakeTimers({
      now: Date.now(),
      toFake: ["Date", "setTimeout", "clearTimeout"],
    });

    let closeCalls = 0;
    const BaseAudioContext = window.AudioContext;

    class SpyAudioContext extends BaseAudioContext {
      close() {
        closeCalls++;
        return super.close();
      }
    }

    window.AudioContext = SpyAudioContext;
    window.webkitAudioContext = SpyAudioContext;
    globalThis.AudioContext = SpyAudioContext;

    let remoteLevel = 0.0005;
    let timestamp = 1000;
    const speakingChanges = [];

    const monitor = new AudioMonitor({
      onSpeakingChange: (_roomId, userId, speaking) => {
        speakingChanges.push([userId, speaking]);
      },
      onVoiceActivity: () => {},
    });

    try {
      monitor.ensure(1, 1, { getAudioTracks: () => [{ kind: "audio" }] }, true);
      monitor.ensure(
        1,
        2,
        { getAudioTracks: () => [{ kind: "audio" }] },
        false,
        {
          receiver: {
            getSynchronizationSources: () => [
              { audioLevel: remoteLevel, timestamp, rtpTimestamp: timestamp },
            ],
          },
        }
      );

      assert.strictEqual(closeCalls, 0);
      monitor.teardown(1, 1);
      assert.strictEqual(
        closeCalls,
        1,
        "closes Web Audio resources once no Web Audio monitors remain"
      );

      for (let i = 0; i < 8; i++) {
        timestamp += 100;
        clock.tick(100);
      }
      remoteLevel = 0.08;
      for (let i = 0; i < 3; i++) {
        timestamp += 100;
        clock.tick(100);
      }
      assert.true(
        speakingChanges.some(([userId, speaking]) => userId === 2 && speaking),
        "continues polling receiver-backed monitors after closing AudioContext"
      );
    } finally {
      monitor.destroyAll();
      clock.restore();
    }
  });
});
