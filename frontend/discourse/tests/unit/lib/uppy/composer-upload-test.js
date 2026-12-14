import { destroy } from "@ember/destroyable";
import { getOwner, setOwner } from "@ember/owner";
import { run } from "@ember/runloop";
import { waitUntil } from "@ember/test-helpers";
import { setupTest } from "ember-qunit";
import { module, test } from "qunit";
import sinon from "sinon";
import { withSilencedDeprecations } from "discourse/lib/deprecated";
import UppyComposerUpload from "discourse/lib/uppy/composer-upload";
import { UploadPreProcessorPlugin } from "discourse/lib/uppy-plugin-base";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import { createFile } from "discourse/tests/helpers/qunit-helpers";

class PassThroughPreProcessor extends UploadPreProcessorPlugin {
  static pluginId = "pass-through-preprocessor";

  _process = (fileIds) => this._emitAllComplete(fileIds);

  install() {
    this._install(this._process);
  }
}

function fakeComposerModel() {
  return { privateMessage: false };
}

function buildUploader(parent, uploadPreProcessors = []) {
  return new UppyComposerUpload(parent, {
    composerEventPrefix: "composer",
    composerModel: fakeComposerModel(),
    uploadMarkdownResolvers: [],
    uploadPreProcessors,
    uploadHandlers: [],
    fileUploadElementId: "file-uploader",
  });
}

function fakeTextManipulation() {
  const noop = () => {};
  return {
    autoGridImages: noop,
    placeholder: {
      insert: noop,
      progress: noop,
      progressComplete: noop,
      success: noop,
      cancel: noop,
      cancelAll: noop,
    },
  };
}

function buildPasteEvent(target, files) {
  const event = new Event("paste", { cancelable: true, bubbles: true });
  Object.defineProperty(event, "target", { value: target });
  event.clipboardData = {
    types: ["Files"],
    files,
    items: [],
    getData: () => "",
  };
  return event;
}

module("Unit | Lib | uppy/composer-upload", function (hooks) {
  setupTest(hooks);

  hooks.beforeEach(function () {
    this.fileInput = document.createElement("input");
    this.fileInput.type = "file";
    this.fileInput.id = "file-uploader";
    document.body.appendChild(this.fileInput);

    this.formEl = document.createElement("form");
    this.editorInput = document.createElement("textarea");
    this.editorInput.className = "d-editor-input";
    this.formEl.appendChild(this.editorInput);
    document.body.appendChild(this.formEl);

    this.parent = {};
    setOwner(this.parent, getOwner(this));
  });

  hooks.afterEach(function () {
    run(() => destroy(this.parent));
    this.fileInput.remove();
    this.formEl.remove();
    sinon.restore();
  });

  test("_pasteEventListener accepts paste from descendants of .d-editor-input", function (assert) {
    const uploader = buildUploader(this.parent);
    uploader.uppyWrapper.uppyInstance = { addFiles: sinon.spy() };

    const nested = document.createElement("span");
    this.editorInput.appendChild(nested);

    const file = createFile("paste.png", "image/png", "data");
    const event = buildPasteEvent(nested, [file]);
    uploader._pasteEventListener(event);

    assert.true(
      event.defaultPrevented,
      "paste from a nested element inside .d-editor-input is captured"
    );
  });

  test("_pasteEventListener accepts paste from a non-first .d-editor-input", function (assert) {
    const earlierInput = document.createElement("textarea");
    earlierInput.className = "d-editor-input";
    document.body.insertBefore(earlierInput, this.formEl);

    try {
      const uploader = buildUploader(this.parent);
      uploader.uppyWrapper.uppyInstance = { addFiles: sinon.spy() };

      const file = createFile("paste.png", "image/png", "data");
      const event = buildPasteEvent(this.editorInput, [file]);
      uploader._pasteEventListener(event);

      assert.true(
        event.defaultPrevented,
        "paste from the second .d-editor-input is captured (closest() walks up from target, not document.querySelector)"
      );
    } finally {
      earlierInput.remove();
    }
  });

  test("_pasteEventListener ignores paste outside .d-editor-input", function (assert) {
    const uploader = buildUploader(this.parent);
    uploader.uppyWrapper.uppyInstance = { addFiles: sinon.spy() };

    const outside = document.createElement("div");
    document.body.appendChild(outside);

    const file = createFile("paste.png", "image/png", "data");
    const event = buildPasteEvent(outside, [file]);
    uploader._pasteEventListener(event);

    assert.false(
      event.defaultPrevented,
      "paste outside .d-editor-input is not captured"
    );

    outside.remove();
  });

  test("setup() called twice tears down the first binding", function (assert) {
    const uploader = buildUploader(this.parent);

    uploader.setup(this.formEl);
    const firstUppy = uploader.uppyWrapper.uppyInstance;
    assert.notStrictEqual(
      firstUppy,
      null,
      "first setup creates an Uppy instance"
    );

    const teardownSpy = sinon.spy(uploader, "teardown");

    uploader.setup(this.formEl);
    assert.true(teardownSpy.calledOnce, "teardown is called once on re-setup");

    assert.notStrictEqual(
      firstUppy,
      uploader.uppyWrapper.uppyInstance,
      "second setup replaces the Uppy instance"
    );
  });

  test("preprocessing completes once per batch after setup() is re-run", async function (assert) {
    pretender.post("/uploads.json", (request) => [
      200,
      { "Content-Type": "application/json" },
      JSON.stringify({
        id: 1,
        url: "/uploads/avatar.png",
        short_url: "upload://avatar.png",
        original_filename: request.requestBody.get("file").name,
      }),
    ]);

    const uploader = buildUploader(this.parent, [
      { pluginClass: PassThroughPreProcessor, optionsResolverFn: () => ({}) },
    ]);
    uploader.textManipulation = fakeTextManipulation();

    const appEvents = getOwner(this).lookup("service:app-events");
    let preprocessedBatches = 0;
    let uploadsComplete = false;
    appEvents.on("composer:uploads-preprocessing-complete", () => {
      preprocessedBatches++;
    });
    appEvents.one("composer:all-uploads-complete", () => {
      uploadsComplete = true;
    });

    uploader.setup(this.formEl);
    uploader.setup(this.formEl);
    await uploader._addFiles([createFile("avatar.png")]);
    await waitUntil(() => uploadsComplete, { timeout: 5000 });

    assert.strictEqual(
      preprocessedBatches,
      1,
      "the rebuilt uploader reports preprocessing complete exactly once"
    );
  });

  test("cancelling a video sent straight to its provider stops and discards it", async function (assert) {
    const owner = getOwner(this);
    owner.lookup("service:site").video_platform = {
      direct_upload_enabled: true,
    };
    owner.lookup("service:site-settings").authorized_extensions = "mp4";

    const requests = [];
    let sending = false;
    pretender.post("/videos/direct-uploads", () => {
      requests.push("create");
      return response({
        video_token: "tok_direct",
        upload_strategy: "put",
        upload_url: "/fake-video-provider/upload",
        headers: {},
      });
    });
    pretender.put(
      "/fake-video-provider/upload",
      () => {
        sending = true;
        return [200, {}, ""];
      },
      true
    );
    pretender.post("/videos/direct-uploads/tok_direct/complete", () => {
      requests.push("complete");
      return response({});
    });
    pretender.delete("/videos/direct-uploads/tok_direct", () => {
      requests.push("discard");
      return [204, {}, ""];
    });

    const uploader = buildUploader(this.parent);
    const textManipulation = fakeTextManipulation();
    let placeholderFile;
    textManipulation.placeholder.insert = (file) => (placeholderFile = file);
    const cancelPlaceholder = sinon.spy(textManipulation.placeholder, "cancel");
    uploader.textManipulation = textManipulation;

    const appEvents = owner.lookup("service:app-events");
    let cancelledFileId;
    appEvents.one("composer:upload-cancelled", (fileId) => {
      cancelledFileId = fileId;
    });

    uploader.setup(this.formEl);
    await uploader._addFiles([createFile("clip.mp4", "video/mp4")]);
    await waitUntil(() => sending, { timeout: 5000 });

    appEvents.trigger("composer:cancel-upload", {
      fileId: placeholderFile.id,
    });
    await waitUntil(() => requests.includes("discard"), { timeout: 5000 });

    assert.deepEqual(
      requests,
      ["create", "discard"],
      "the transfer is stopped and the upload is never completed"
    );
    assert.strictEqual(
      cancelledFileId,
      placeholderFile.id,
      "the composer is told which upload was cancelled"
    );
    assert.true(
      cancelPlaceholder.calledWith(placeholderFile),
      "its placeholder is removed"
    );
  });

  test("a video sent straight to its provider shows how much of it was sent", async function (assert) {
    const owner = getOwner(this);
    owner.lookup("service:site").video_platform = {
      direct_upload_enabled: true,
    };
    owner.lookup("service:site-settings").authorized_extensions = "mp4";

    let sending = false;
    let discarded = false;
    pretender.post("/videos/direct-uploads", () =>
      response({
        video_token: "tok_direct",
        upload_strategy: "put",
        upload_url: "/fake-video-provider/upload",
        headers: {},
      })
    );
    pretender.put(
      "/fake-video-provider/upload",
      () => {
        sending = true;
        return [200, {}, ""];
      },
      true
    );
    pretender.delete("/videos/direct-uploads/tok_direct", () => {
      discarded = true;
      return [204, {}, ""];
    });

    const uploader = buildUploader(this.parent);
    const textManipulation = fakeTextManipulation();
    let placeholderFile;
    textManipulation.placeholder.insert = (file) => (placeholderFile = file);
    uploader.textManipulation = textManipulation;

    uploader.setup(this.formEl);
    await uploader._addFiles([createFile("clip.mp4", "video/mp4")]);
    await waitUntil(() => sending, { timeout: 5000 });

    const composer = owner.lookup("service:composer");
    assert.true(composer.isUploading, "the composer says a file is uploading");
    assert.false(
      composer.isProcessingUpload,
      "and not that it is being processed, which hides the percentage"
    );

    owner.lookup("service:app-events").trigger("composer:cancel-upload", {
      fileId: placeholderFile.id,
    });
    await waitUntil(() => discarded, { timeout: 5000 });
  });

  test("destroying the parent tears down", function (assert) {
    const uploader = buildUploader(this.parent);
    uploader.setup(this.formEl);
    const uppyDestroy = sinon.spy(uploader.uppyWrapper.uppyInstance, "destroy");

    run(() => destroy(this.parent));

    assert.true(uppyDestroy.calledOnce, "destroys the Uppy instance");
  });

  test("teardown can run more than once", function (assert) {
    const uploader = buildUploader(this.parent);
    uploader.setup(this.formEl);

    uploader.teardown();
    uploader.teardown();

    assert.strictEqual(
      uploader.uppyWrapper.uppyInstance,
      null,
      "leaves no Uppy instance"
    );
  });

  test("still accepts an owner", function (assert) {
    const owner = getOwner(this);
    const uploader = withSilencedDeprecations(
      "discourse.uppy-composer-upload-owner",
      () => buildUploader(owner)
    );

    assert.strictEqual(getOwner(uploader), owner, "uses it as the owner");
  });

  test("dropping a second file does not re-start an in-flight direct video upload", async function (assert) {
    const owner = getOwner(this);
    owner.lookup("service:site").video_platform = {
      direct_upload_enabled: true,
    };
    owner.lookup("service:site-settings").authorized_extensions = "mp4|png";

    let createCalls = 0;
    let firstPutStarted = false;
    let deleteCalls = 0;
    pretender.post("/videos/direct-uploads", () => {
      createCalls += 1;
      return response({
        video_token: `tok_direct_${createCalls}`,
        upload_strategy: "put",
        upload_url: `/fake-video-provider/upload/${createCalls}`,
        headers: {},
      });
    });
    pretender.put(
      "/fake-video-provider/upload/:id",
      (request) => {
        if (request.params.id === "1") {
          firstPutStarted = true;
        }
        return [200, {}, ""];
      },
      true
    );
    pretender.delete("/videos/direct-uploads/:token", () => {
      deleteCalls += 1;
      return [204, {}, ""];
    });

    const uploader = buildUploader(this.parent);
    uploader.textManipulation = fakeTextManipulation();
    uploader.setup(this.formEl);

    await uploader._addFiles([createFile("first.mp4", "video/mp4")]);
    await waitUntil(() => firstPutStarted, { timeout: 5000 });

    await uploader._addFiles([createFile("second.mp4", "video/mp4")]);
    await waitUntil(() => createCalls === 2, { timeout: 5000 });

    assert.strictEqual(
      createCalls,
      2,
      "each video triggers direct-upload creation only once"
    );

    uploader.teardown();
    await waitUntil(() => deleteCalls === 2, { timeout: 5000 });
  });
});
