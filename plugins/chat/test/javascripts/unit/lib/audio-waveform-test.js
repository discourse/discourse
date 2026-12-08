import { setupTest } from "ember-qunit";
import { module, test } from "qunit";
import {
  encodeAudioWaveform,
  getVoiceMessageUpload,
  normalizeAudioPeaks,
} from "discourse/plugins/chat/discourse/lib/audio-waveform";

module("Unit | Lib | audio-waveform", function (hooks) {
  setupTest(hooks);

  test("normalizes real amplitude differences", function (assert) {
    const waveform = normalizeAudioPeaks([0.05, 0.2, 1, 0.1], 4);

    assert.strictEqual(waveform.length, 4, "one height is returned per bar");
    assert.true(waveform[0] < waveform[1], "quieter audio is shorter");
    assert.strictEqual(waveform[2], 255, "the loudest section uses full range");
    assert.true(waveform[3] < waveform[2], "the final quiet section recedes");
  });

  test("preserves silence", function (assert) {
    const waveform = normalizeAudioPeaks([0, 0, 0, 0], 4);

    assert.deepEqual(waveform, [0, 0, 0, 0], "silence is not embellished");
  });

  test("encodes a bounded upload value", function (assert) {
    const encoded = encodeAudioWaveform([0.25, 0.5, 1]);

    assert.strictEqual(
      window.atob(encoded).length,
      40,
      "the encoded metadata always has one byte per player bar"
    );
  });

  test("identifies a single recorded audio upload as a voice message", function (assert) {
    const upload = {
      original_filename: "voice-message.weba",
      audio_duration_ms: 3000,
      audio_waveform: Array(40).fill(1),
    };

    assert.strictEqual(getVoiceMessageUpload([upload]), upload);
    assert.strictEqual(
      getVoiceMessageUpload([
        { original_filename: "song.mp3", audio_duration_ms: 3000 },
      ]),
      undefined,
      "audio without a recorded waveform is not a voice message"
    );
    assert.strictEqual(
      getVoiceMessageUpload([{ ...upload, original_filename: "photo.jpg" }]),
      undefined,
      "non-audio uploads are rejected"
    );
    assert.strictEqual(
      getVoiceMessageUpload([upload, upload]),
      undefined,
      "multi-upload messages are not treated as voice messages"
    );
  });
});
