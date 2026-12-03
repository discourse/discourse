import { waitUntil } from "@ember/test-helpers";
import { setupTest } from "ember-qunit";
import { module, test } from "qunit";
import { performDirectVideoUpload } from "discourse/lib/uppy/video-direct-upload";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import { createFile } from "discourse/tests/helpers/qunit-helpers";

const PROVIDER_URL = "/fake-video-provider/upload";

module("Unit | Lib | uppy/video-direct-upload", function (hooks) {
  setupTest(hooks);

  hooks.beforeEach(function () {
    this.requests = [];
    const record = (name, result) => () => {
      this.requests.push(name);
      return result;
    };

    pretender.post(
      "/videos/direct-uploads",
      record(
        "create",
        response({
          video_token: "tok_direct",
          upload_strategy: "put",
          upload_url: PROVIDER_URL,
          headers: {},
        })
      )
    );
    pretender.post(
      "/videos/direct-uploads/tok_direct/complete",
      record(
        "complete",
        response({
          id: 9,
          url: "/uploads/short-url/abc.mp4",
          short_url: "upload://abc.mp4",
          short_path: "/uploads/short-url/abc.mp4",
          original_filename: "clip.mp4",
          extension: "mp4",
        })
      )
    );
    pretender.delete(
      "/videos/direct-uploads/tok_direct",
      record("discard", [204, {}, ""])
    );
  });

  test("a finished upload is kept", async function (assert) {
    pretender.put(PROVIDER_URL, () => [200, {}, ""]);

    const { upload, markdown } = await performDirectVideoUpload(
      createFile("clip.mp4", "video/mp4")
    );

    assert.strictEqual(upload.id, 9, "the completed upload is returned");
    assert.true(
      markdown.includes("upload://abc.mp4"),
      "with the markdown that embeds it"
    );
    assert.deepEqual(
      this.requests,
      ["create", "complete"],
      "the provider is not asked to discard it"
    );
  });

  test("aborting while the file is being sent discards the upload", async function (assert) {
    let sending = false;
    pretender.put(
      PROVIDER_URL,
      () => {
        sending = true;
        return [200, {}, ""];
      },
      true
    );
    const controller = new AbortController();

    const uploading = performDirectVideoUpload(
      createFile("clip.mp4", "video/mp4"),
      { signal: controller.signal }
    );
    const outcome = uploading.then(
      () => "finished",
      (error) => error.name
    );
    await waitUntil(() => sending, { timeout: 5000 });
    controller.abort();

    assert.strictEqual(
      await outcome,
      "AbortError",
      "the caller learns that the upload was aborted"
    );
    assert.deepEqual(
      this.requests,
      ["create", "discard"],
      "the upload is discarded and never completed"
    );
  });

  test("aborting before the provider was contacted sends nothing", async function (assert) {
    const controller = new AbortController();
    controller.abort();

    const outcome = await performDirectVideoUpload(
      createFile("clip.mp4", "video/mp4"),
      { signal: controller.signal }
    ).then(
      () => "finished",
      (error) => error.name
    );

    assert.strictEqual(outcome, "AbortError", "the upload is aborted");
    assert.deepEqual(this.requests, [], "no upload was ever started");
  });

  test("a transfer that fails discards the upload", async function (assert) {
    pretender.put(PROVIDER_URL, () => [500, {}, ""]);

    const outcome = await performDirectVideoUpload(
      createFile("clip.mp4", "video/mp4")
    ).then(
      () => "finished",
      () => "failed"
    );

    assert.strictEqual(outcome, "failed", "the failure reaches the caller");
    assert.deepEqual(
      this.requests,
      ["create", "discard"],
      "what the provider received is discarded"
    );
  });
});
