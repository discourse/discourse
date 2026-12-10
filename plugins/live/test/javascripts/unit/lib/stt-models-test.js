import { setupTest } from "ember-qunit";
import { module, test } from "qunit";
import {
  DEFAULT_STT_MODEL,
  preferredSttModel,
  setPreferredSttModel,
  STT_MODELS,
  sttModelEngine,
  sttModelLanguages,
  sttModelUrl,
} from "discourse/plugins/live/discourse/lib/live/stt-models";

module("Live | Unit | Lib | stt-models", function (hooks) {
  setupTest(hooks);

  hooks.beforeEach(function () {
    localStorage.removeItem("voice:stt-model");
  });

  hooks.afterEach(function () {
    localStorage.removeItem("voice:stt-model");
  });

  test("defaults to Cohere Transcribe 2 Nano", function (assert) {
    assert.strictEqual(DEFAULT_STT_MODEL, "cohere_2_nano");
    assert.strictEqual(preferredSttModel(), "cohere_2_nano");
  });

  test("remembers a chosen model and ignores unknown ones", function (assert) {
    setPreferredSttModel("ultra");
    assert.strictEqual(preferredSttModel(), "ultra");

    setPreferredSttModel("v3");
    assert.strictEqual(
      preferredSttModel(),
      "ultra",
      "unknown ids aren't stored"
    );

    localStorage.setItem("voice:stt-model", "v3");
    assert.strictEqual(
      preferredSttModel(),
      "cohere_2_nano",
      "a stale stored id falls back to the default"
    );
  });

  test("model URLs are commit-pinned by default and resolve under a mirror when configured", function (assert) {
    assert.true(
      /^https:\/\/huggingface\.co\/Discourse\/Discourse-STT\/resolve\/[0-9a-f]{40}\/ultra-q4$/.test(
        sttModelUrl("ultra")
      ),
      "Parakeet default URL is pinned to a commit"
    );
    assert.true(
      /^https:\/\/huggingface\.co\/Discourse\/Discourse-STT\/resolve\/[0-9a-f]{40}\/cohere-transcribe-2-q4$/.test(
        sttModelUrl("cohere_2")
      ),
      "Cohere Transcribe 2 default URL is pinned to a commit"
    );
    assert.true(
      /^https:\/\/huggingface\.co\/Discourse\/Discourse-STT\/resolve\/[0-9a-f]{40}\/cohere-transcribe-2-nano-q4$/.test(
        sttModelUrl("cohere_2_nano")
      ),
      "Cohere Transcribe 2 Nano default URL is pinned to a commit"
    );

    assert.strictEqual(
      sttModelUrl("redux", "https://cdn.example.com/stt/"),
      "https://cdn.example.com/stt/redux-w2a8"
    );
    assert.strictEqual(
      sttModelUrl("cohere_2", "https://cdn.example.com/stt/"),
      "https://cdn.example.com/stt/cohere-transcribe-2-q4"
    );
    assert.strictEqual(
      sttModelUrl("cohere_2_nano", "https://cdn.example.com/stt/"),
      "https://cdn.example.com/stt/cohere-transcribe-2-nano-q4"
    );
    assert.deepEqual(Object.keys(STT_MODELS), [
      "cohere_2_nano",
      "cohere_2",
      "ultra",
      "redux",
    ]);
  });

  test("exposes engine and language list for each model", function (assert) {
    assert.strictEqual(sttModelEngine("ultra"), "parakeet");
    assert.strictEqual(sttModelEngine("redux"), "parakeet");
    assert.strictEqual(sttModelEngine("cohere_2"), "cohere");
    assert.strictEqual(sttModelEngine("cohere_2_nano"), "cohere");

    assert.true(sttModelLanguages("ultra").includes("Russian"));
    assert.true(sttModelLanguages("cohere_2_nano").includes("Japanese"));
  });
});
