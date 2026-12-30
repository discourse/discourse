import { getOwner } from "@ember/owner";
import {
  click,
  fillIn,
  find,
  findAll,
  focus,
  settled,
  triggerEvent,
  triggerKeyEvent,
  visit,
  waitFor,
  waitUntil,
} from "@ember/test-helpers";
import { test } from "qunit";
import { Promise } from "rsvp";
import sinon from "sinon";
import { withPluginApi } from "discourse/lib/plugin-api";
import { authorizedExtensions, dialog } from "discourse/lib/uploads";
import UppyMediaOptimization from "discourse/lib/uppy-media-optimization-plugin";
import {
  acceptance,
  chromeTest,
  createFile,
  paste,
  silenceConsoleErrorsMatching,
} from "discourse/tests/helpers/qunit-helpers";
import I18n, { i18n } from "discourse-i18n";

let uploadNumber = 1;

function pretender(server, helper) {
  server.post("/uploads/lookup-urls", () => {
    return helper.response([
      {
        url: "/images/discourse-logo-sketch-small.png",
        short_path: "/uploads/short-url/yoj8pf9DdIeHRRULyw7i57GAYdz.jpeg",
        short_url: "upload://yoj8pf9DdIeHRRULyw7i57GAYdz.jpeg",
      },
      {
        url: "/images/discourse-logo-sketch-small.png",
        short_path: "/uploads/short-url/sdfljsdfgjlkwg4328.jpeg",
        short_url: "upload://sdfljsdfgjlkwg4328.jpeg",
      },
    ]);
  });

  server.post(
    "/uploads.json",
    () => {
      let response;
      if (uploadNumber === 1) {
        response = {
          extension: "jpeg",
          filesize: 126177,
          height: 800,
          human_filesize: "123 KB",
          id: 202,
          original_filename: "avatar.PNG.jpg",
          retain_hours: null,
          short_path: "/uploads/short-url/yoj8pf9DdIeHRRULyw7i57GAYdz.jpeg",
          short_url: "upload://yoj8pf9DdIeHRRULyw7i57GAYdz.jpeg",
          thumbnail_height: 320,
          thumbnail_width: 690,
          url: "/images/discourse-logo-sketch-small.png",
          width: 1920,
        };
        uploadNumber += 1;
      } else {
        response = {
          extension: "jpeg",
          filesize: 4322,
          height: 800,
          human_filesize: "566 KB",
          id: 202,
          original_filename: "avatar2.PNG.jpg",
          retain_hours: null,
          short_path: "/uploads/short-url/sdfljsdfgjlkwg4328.jpeg",
          short_url: "upload://sdfljsdfgjlkwg4328.jpeg",
          thumbnail_height: 320,
          thumbnail_width: 690,
          url: "/images/discourse-logo-sketch-small.png",
          width: 1920,
        };
      }
      return helper.response(response);
    },
    500 // this delay is important to slow down the uploads a bit so we can click elements in the UI like the cancel button
  );
}

acceptance("Uppy Composer Attachment - Upload Placeholder", function (needs) {
  needs.user();
  needs.pretender(pretender);
  needs.settings({
    simultaneous_uploads: 2,
    enable_rich_text_paste: true,
    allow_uncategorized_topics: true,
  });
  needs.hooks.afterEach(() => {
    uploadNumber = 1;
  });

  test("should insert the Uploading placeholder then the complete image placeholder", async function (assert) {
    await visit("/");
    await click("#create-topic");
    await fillIn(".d-editor-input", "The image:\n");
    const appEvents = getOwner(this).lookup("service:app-events");
    const done = assert.async();
    const cancellations = [];

    appEvents.on("composer:upload-cancelled", () =>
      cancellations.push("upload-cancelled")
    );
    appEvents.on("composer:uploads-cancelled", () =>
      cancellations.push("uploads-cancelled")
    );

    appEvents.on("composer:all-uploads-complete", async () => {
      await settled();
      assert
        .dom(".d-editor-input")
        .hasValue(
          "The image:\n![avatar.PNG|690x320](upload://yoj8pf9DdIeHRRULyw7i57GAYdz.jpeg)\n"
        );
      assert.dom("#reply-title").isFocused();
      assert.deepEqual(
        cancellations,
        [],
        "the successful upload is not reported as cancelled"
      );
      done();
    });

    appEvents.on("composer:upload-started", () => {
      assert
        .dom(".d-editor-input")
        .hasValue("The image:\n[Uploading: avatar.png…]()\n");
      find("#reply-title").focus();
      assert.dom("#reply-title").isFocused("focus moved to the title");
    });

    appEvents.on("composer:uploads-preprocessing-complete", () => {
      assert.dom("#reply-title").isFocused("preprocessing preserves focus");
    });

    const image = createFile("avatar.png");
    appEvents.trigger("composer:add-files", image);
  });

  // TODO: On Firefox Evergreen this often fails, because the order of uploads
  // in markdown is reversed
  chromeTest(
    "handles adding one file for upload then adding another when the first is still in progress",
    async function (assert) {
      await visit("/");
      await click("#create-topic");
      await fillIn(".d-editor-input", "The image:\n");
      const appEvents = getOwner(this).lookup("service:app-events");
      const done = assert.async();

      appEvents.on("composer:all-uploads-complete", async () => {
        await settled();
        assert
          .dom(".d-editor-input")
          .hasValue(
            "The image:\n![avatar.PNG|690x320](upload://yoj8pf9DdIeHRRULyw7i57GAYdz.jpeg)\n![avatar2.PNG|690x320](upload://sdfljsdfgjlkwg4328.jpeg)\n"
          );
        done();
      });

      let image2Added = false;
      appEvents.on("composer:upload-started", () => {
        if (!image2Added) {
          appEvents.trigger("composer:add-files", image2);
          image2Added = true;
        }
      });

      const image1 = createFile("avatar.png");
      const image2 = createFile("avatar2.png");
      appEvents.trigger("composer:add-files", image1);
    }
  );

  test("should handle placeholders correctly even if the OS rewrites ellipses", async function (assert) {
    const execCommand = document.execCommand;
    sinon.stub(document, "execCommand").callsFake(function (...args) {
      if (args[0] === "insertText") {
        args[2] = args[2].replace("...", "…");
      }
      return execCommand.call(document, ...args);
    });

    await visit("/");
    await click("#create-topic");
    await fillIn(".d-editor-input", "The image:\n");
    const appEvents = getOwner(this).lookup("service:app-events");
    const done = assert.async();

    appEvents.on("composer:all-uploads-complete", async () => {
      await settled();
      assert
        .dom(".d-editor-input")
        .hasValue(
          "The image:\n![avatar.PNG|690x320](upload://yoj8pf9DdIeHRRULyw7i57GAYdz.jpeg)\n"
        );
      done();
    });

    appEvents.on("composer:upload-started", () => {
      assert
        .dom(".d-editor-input")
        .hasValue("The image:\n[Uploading: avatar.png…]()\n");
    });

    const image = createFile("avatar.png");
    appEvents.trigger("composer:add-files", image);
  });

  test("should error if too many files are added at once", async function (assert) {
    await visit("/");
    await click("#create-topic");
    const appEvents = getOwner(this).lookup("service:app-events");
    const image = createFile("avatar.png");
    const image1 = createFile("avatar1.png");
    const image2 = createFile("avatar2.png");
    const done = assert.async();
    appEvents.on("composer:uploads-aborted", async () => {
      await settled();
      assert.dom(".dialog-body").hasText(
        i18n("post.errors.too_many_dragged_and_dropped_files", {
          count: 2,
        }),
        "warns about too many files added"
      );

      await click(".dialog-footer .btn-primary");

      done();
    });

    appEvents.trigger("composer:add-files", [image, image1, image2]);
  });

  test("should error if an unauthorized extension file is added", async function (assert) {
    await visit("/");
    await click("#create-topic");
    const appEvents = getOwner(this).lookup("service:app-events");
    const jsonFile = createFile("something.json", "application/json");
    const done = assert.async();

    appEvents.on("composer:uploads-aborted", async () => {
      await settled();
      assert.dom(".dialog-body").hasText(
        i18n("post.errors.upload_not_authorized", {
          authorized_extensions: authorizedExtensions(
            false,
            this.siteSettings
          ).join(", "),
        }),
        "warns about unauthorized extensions"
      );

      await click(".dialog-footer .btn-primary");

      done();
    });

    appEvents.trigger("composer:add-files", [jsonFile]);
  });

  test("cancelling uploads clears the placeholders out", async function (assert) {
    const consoleErrorStub = silenceConsoleErrorsMatching("[Uppy]");

    await visit("/");
    await click("#create-topic");
    await fillIn(".d-editor-input", "The image:\n");

    const image = createFile("avatar.png");
    const image2 = createFile("avatar2.png");

    const appEvents = getOwner(this).lookup("service:app-events");
    let uploadStarted = 0;
    appEvents.on("composer:upload-started", () => {
      uploadStarted++;

      if (uploadStarted === 2) {
        assert
          .dom(".d-editor-input")
          .hasValue(
            "The image:\n[Uploading: avatar.png…]()\n[Uploading: avatar2.png…]()\n",
            "it should show the upload placeholders when the upload starts"
          );
      }
    });
    appEvents.on("composer:uploads-cancelled", () => {
      assert
        .dom(".d-editor-input")
        .hasValue("The image:\n", "it should clear the cancelled placeholders");
    });

    await new Promise(function (resolve) {
      appEvents.on("composer:uploads-preprocessing-complete", function () {
        resolve();
      });
      appEvents.trigger("composer:add-files", [image, image2]);
    });
    await click("#cancel-file-upload");

    consoleErrorStub.restore();
  });

  test("should insert a newline before and after an image when pasting in the end of the line", async function (assert) {
    await visit("/");
    await click("#create-topic");
    await fillIn(".d-editor-input", "The image:");
    const appEvents = getOwner(this).lookup("service:app-events");
    const done = assert.async();

    appEvents.on("composer:upload-started", () => {
      assert
        .dom(".d-editor-input")
        .hasValue("The image:\n[Uploading: avatar.png…]()\n");
    });

    appEvents.on("composer:all-uploads-complete", async () => {
      await settled();
      assert
        .dom(".d-editor-input")
        .hasValue(
          "The image:\n![avatar.PNG|690x320](upload://yoj8pf9DdIeHRRULyw7i57GAYdz.jpeg)\n"
        );
      done();
    });

    const image = createFile("avatar.png");
    appEvents.trigger("composer:add-files", image);
  });

  test("should insert a newline before and after an image when pasting in the middle of the line", async function (assert) {
    await visit("/");
    await click("#create-topic");
    await fillIn(".d-editor-input", "The image: Text after the image.");
    const textArea = find(".d-editor-input");
    textArea.selectionStart = 10;
    textArea.selectionEnd = 10;

    const appEvents = getOwner(this).lookup("service:app-events");
    const done = assert.async();

    appEvents.on("composer:upload-started", () => {
      assert
        .dom(".d-editor-input")
        .hasValue(
          "The image:\n[Uploading: avatar.png…]()\n Text after the image."
        );
    });

    appEvents.on("composer:all-uploads-complete", async () => {
      await settled();
      assert
        .dom(".d-editor-input")
        .hasValue(
          "The image:\n![avatar.PNG|690x320](upload://yoj8pf9DdIeHRRULyw7i57GAYdz.jpeg)\n Text after the image."
        );
      done();
    });

    const image = createFile("avatar.png");
    appEvents.trigger("composer:add-files", image);
  });

  test("should insert a newline before and after an image when pasting with text selected", async function (assert) {
    await visit("/");
    await click("#create-topic");
    await fillIn(
      ".d-editor-input",
      "The image: [paste here] Text after the image."
    );
    const textArea = find(".d-editor-input");
    textArea.selectionStart = 10;
    textArea.selectionEnd = 23;

    const appEvents = getOwner(this).lookup("service:app-events");
    const done = assert.async();

    appEvents.on("composer:upload-started", () => {
      assert
        .dom(".d-editor-input")
        .hasValue(
          "The image:\n[Uploading: avatar.png…]()\n Text after the image."
        );
    });

    appEvents.on("composer:all-uploads-complete", async () => {
      await settled();
      assert
        .dom(".d-editor-input")
        .hasValue(
          "The image:\n![avatar.PNG|690x320](upload://yoj8pf9DdIeHRRULyw7i57GAYdz.jpeg)\n Text after the image."
        );
      done();
    });

    const image = createFile("avatar.png");
    appEvents.trigger("composer:add-files", image);
  });

  test("should insert a newline only after an image when pasting into an empty composer", async function (assert) {
    await visit("/");
    await click("#create-topic");
    const appEvents = getOwner(this).lookup("service:app-events");
    const done = assert.async();

    appEvents.on("composer:upload-started", () => {
      assert.dom(".d-editor-input").hasValue("[Uploading: avatar.png…]()\n");
    });

    appEvents.on("composer:all-uploads-complete", async () => {
      await settled();
      assert
        .dom(".d-editor-input")
        .hasValue(
          "![avatar.PNG|690x320](upload://yoj8pf9DdIeHRRULyw7i57GAYdz.jpeg)\n"
        );
      done();
    });

    const image = createFile("avatar.png");
    appEvents.trigger("composer:add-files", image);
  });

  test("should insert a newline only after an image when pasting into a blank line", async function (assert) {
    await visit("/");
    await click("#create-topic");
    await fillIn(".d-editor-input", "The image:\n");
    const appEvents = getOwner(this).lookup("service:app-events");
    const done = assert.async();

    appEvents.on("composer:upload-started", () => {
      assert
        .dom(".d-editor-input")
        .hasValue("The image:\n[Uploading: avatar.png…]()\n");
    });

    appEvents.on("composer:all-uploads-complete", async () => {
      await settled();
      assert
        .dom(".d-editor-input")
        .hasValue(
          "The image:\n![avatar.PNG|690x320](upload://yoj8pf9DdIeHRRULyw7i57GAYdz.jpeg)\n"
        );
      done();
    });

    const image = createFile("avatar.png");
    appEvents.trigger("composer:add-files", image);
  });

  test("places cursor properly after inserting a placeholder", async function (assert) {
    const appEvents = getOwner(this).lookup("service:app-events");
    const done = assert.async();

    await visit("/");
    await click("#create-topic");
    await fillIn(".d-editor-input", "The image:\ntext after image");
    const input = find(".d-editor-input");
    input.selectionStart = 10;
    input.selectionEnd = 10;

    appEvents.on("composer:all-uploads-complete", async () => {
      await settled();
      // after uploading we have this in the textarea:
      // "The image:\n![avatar.PNG|690x320](upload://yoj8pf9DdIeHRRULyw7i57GAYdz.jpeg)\ntext after image"
      // cursor should be just before "text after image":
      assert.dom(".d-editor-input").hasProperty("selectionStart", 76);
      assert.dom(".d-editor-input").hasProperty("selectionEnd", 76);
      done();
    });

    const image = createFile("avatar.png");
    appEvents.trigger("composer:add-files", image);
  });

  test("should be able to paste a table with files and not upload the files", async function (assert) {
    await visit("/");
    await click("#create-topic");
    const appEvents = getOwner(this).lookup("service:app-events");
    const done = assert.async();

    let uppyEventFired = false;

    appEvents.on("composer:upload-started", () => {
      uppyEventFired = true;
    });

    await focus(".d-editor-input");
    await paste(".d-editor", "\ta\tb\n1\t2\t3", {
      types: ["text/plain", "Files"],
      files: [createFile("avatar.png")],
    });

    assert
      .dom(".d-editor-input")
      .hasValue(
        "||a|b|\n|---|---|---|\n|1|2|3|\n",
        "only the plain text table is pasted"
      );
    assert.false(uppyEventFired, "uppy does not start uploading the file");
    done();
  });
});

acceptance("Uppy Composer Attachment - Auto Image Grid", function (needs) {
  needs.user({ "user_option.composition_mode": 1 });
  needs.pretender(pretender);
  needs.settings({
    simultaneous_uploads: 3,
    enable_auto_grid_images: true,
    allow_uncategorized_topics: true,
  });
  needs.hooks.afterEach(() => {
    uploadNumber = 1;
  });

  test("auto-grids previewable images with localized placeholders", async function (assert) {
    sinon
      .stub(I18n.translations[I18n.locale].js, "uploading_filename")
      .value("正在上传：%{filename}…");
    await visit("/new-topic");

    const appEvents = getOwner(this).lookup("service:app-events");
    const uploadsComplete = new Promise((resolve) => {
      appEvents.one("composer:all-uploads-complete", resolve);
    });
    const dataTransfer = new DataTransfer();
    ["image-1.png", "image-2.png", "image-3.png"].forEach((filename) => {
      dataTransfer.items.add(createFile(filename));
    });

    await triggerEvent(".ProseMirror", "drop", { dataTransfer });
    await waitFor(".composer-image-grid");

    assert
      .dom(".composer-image-grid .upload-placeholder.--image")
      .exists({ count: 3 }, "previewable images are gridded while uploading");

    await uploadsComplete;
  });

  test("auto-grids MIME-less images dropped from the filesystem", async function (assert) {
    await visit("/new-topic");

    const appEvents = getOwner(this).lookup("service:app-events");
    const uploadsComplete = new Promise((resolve) => {
      appEvents.one("composer:all-uploads-complete", resolve);
    });
    const dataTransfer = new DataTransfer();
    ["IMG_1.HEIC", "IMG_2.HEIC", "IMG_3.HEIC"].forEach((filename) => {
      dataTransfer.items.add(createFile(filename, ""));
    });

    await triggerEvent(".ProseMirror", "drop", { dataTransfer });
    await waitFor(".composer-image-grid .upload-placeholder.--file");

    assert
      .dom(".composer-image-grid")
      .exists({ count: 1 }, "the image filenames create one grid immediately");
    assert
      .dom(".composer-image-grid .upload-placeholder.--file")
      .exists(
        { count: 3 },
        "the pending HEIC uploads use file placeholders inside the grid"
      );

    await uploadsComplete;
    await settled();

    assert
      .dom(".composer-image-node")
      .exists({ count: 3 }, "all completed images are present");
    assert.deepEqual(
      findAll(".composer-image-node img").map((img) =>
        img.getAttribute("data-orig-src")
      ),
      [
        "upload://yoj8pf9DdIeHRRULyw7i57GAYdz.jpeg",
        "upload://sdfljsdfgjlkwg4328.jpeg",
        "upload://sdfljsdfgjlkwg4328.jpeg",
      ],
      "the final images retain their returned upload URLs"
    );
    assert
      .dom(".composer-image-grid")
      .exists({ count: 1 }, "the completed drop preserves the grid");
    assert
      .dom(".composer-image-grid .composer-image-node")
      .exists({ count: 3 }, "the completed images are placed in the grid");
    assert
      .dom(".composer-image-grid .upload-placeholder.--file")
      .doesNotExist("the completed uploads no longer use file placeholders");
  });
});

acceptance("Uppy Composer Attachment - Rich Editor", function (needs) {
  needs.user({ "user_option.composition_mode": 1 });
  needs.pretender(pretender);
  needs.settings({ allow_uncategorized_topics: true });
  needs.hooks.afterEach(() => {
    uploadNumber = 1;
  });

  test("does not cancel an upload once it succeeds", async function (assert) {
    await visit("/new-topic");

    const appEvents = getOwner(this).lookup("service:app-events");
    const cancellations = [];
    appEvents.on("composer:upload-cancelled", () =>
      cancellations.push("upload-cancelled")
    );
    appEvents.on("composer:uploads-cancelled", () =>
      cancellations.push("uploads-cancelled")
    );
    const uploadsComplete = new Promise((resolve) => {
      appEvents.one("composer:all-uploads-complete", resolve);
    });

    appEvents.trigger("composer:add-files", createFile("avatar.png"));
    await uploadsComplete;
    await settled();

    assert
      .dom(".composer-image-node img")
      .hasAttribute(
        "data-orig-src",
        "upload://yoj8pf9DdIeHRRULyw7i57GAYdz.jpeg",
        "the uploaded image replaces the placeholder"
      );
    assert.deepEqual(
      cancellations,
      [],
      "the successful upload is not reported as cancelled"
    );
  });

  test("cancels the upload when its placeholder is deleted", async function (assert) {
    await visit("/new-topic");

    const appEvents = getOwner(this).lookup("service:app-events");
    const uploadCancelled = new Promise((resolve) => {
      appEvents.one("composer:upload-cancelled", resolve);
    });

    appEvents.trigger("composer:add-files", createFile("avatar.png"));
    await waitFor(".upload-placeholder.--image img");
    await click(".upload-placeholder.--image img");
    await triggerKeyEvent(".ProseMirror", "keydown", "Backspace");
    await uploadCancelled;
    await settled();

    assert
      .dom(".upload-placeholder")
      .doesNotExist("the deleted placeholder stays removed");
    assert
      .dom(".composer-image-node img")
      .doesNotExist("the cancelled upload is not inserted");
  });
});

let optimizeFn;
let runParallel = true;

class TestMediaOptimization extends UppyMediaOptimization {
  static pluginId = "test-media-optimization";
}

function registerTestOptimizer() {
  withPluginApi((api) => {
    api.addComposerUploadPreProcessor(TestMediaOptimization, () => ({
      optimizeFn: (file) => optimizeFn(file),
      runParallel,
    }));
  });
}

acceptance(
  "Uppy Composer Attachment - Cancelling during processing",
  function (needs) {
    async function cancelOneOfTwoFiles(owner, assert) {
      let stuckFileId;
      optimizeFn = (file) => {
        if (file.name === "stuck.png") {
          stuckFileId = file.id;
          return new Promise(() => {});
        }
        return Promise.resolve();
      };

      await visit("/");
      await click("#create-topic");
      await fillIn(".d-editor-input", "A long post\n");

      const appEvents = owner.lookup("service:app-events");
      const composer = owner.lookup("service:composer");
      const uploadsComplete = new Promise((resolve) =>
        appEvents.one("composer:all-uploads-complete", resolve)
      );

      appEvents.trigger("composer:add-files", [
        createFile("stuck.png"),
        createFile("avatar.png"),
      ]);

      await waitUntil(() => stuckFileId);
      appEvents.trigger("composer:cancel-upload", { fileId: stuckFileId });
      await uploadsComplete;
      await settled();

      assert
        .dom(".d-editor-input")
        .hasValue(
          "A long post\n![avatar.PNG|690x320](upload://yoj8pf9DdIeHRRULyw7i57GAYdz.jpeg)\n",
          "the cancelled file is removed and the other one is uploaded"
        );
      assert.false(
        composer.isProcessingUpload,
        "the composer is no longer processing"
      );
    }

    needs.user();
    needs.pretender(pretender);
    needs.settings({ allow_uncategorized_topics: true });
    needs.hooks.beforeEach(() => {
      runParallel = true;
      registerTestOptimizer();
    });
    needs.hooks.afterEach(() => {
      uploadNumber = 1;
    });

    test("cancels a stuck upload without touching the rest of the post", async function (assert) {
      optimizeFn = () => new Promise(() => {});

      await visit("/");
      await click("#create-topic");
      await fillIn(".d-editor-input", "A long post\n");

      const appEvents = getOwner(this).lookup("service:app-events");
      const composer = getOwner(this).lookup("service:composer");
      appEvents.trigger("composer:add-files", createFile("avatar.png"));

      await waitUntil(() =>
        find(".d-editor-input").value.includes("[Processing: avatar.png…]()")
      );
      assert
        .dom("#cancel-file-upload")
        .exists("the upload can be cancelled while it is processing");

      await click("#cancel-file-upload");

      assert
        .dom(".d-editor-input")
        .hasValue("A long post\n", "only the upload placeholder is removed");
      assert
        .dom("#file-uploading")
        .doesNotExist("the upload indicator is cleared");
      assert.false(composer.isUploading, "the composer is no longer uploading");
      assert.false(
        composer.isProcessingUpload,
        "the composer is no longer processing"
      );
      assert.dom("#reply-control.open").exists("the composer stays open");
    });

    test("cancelling one file mid-processing lets the others finish", async function (assert) {
      await cancelOneOfTwoFiles(getOwner(this), assert);
    });

    test("cancelling one file mid-processing lets the others finish when processing serially", async function (assert) {
      runParallel = false;
      await cancelOneOfTwoFiles(getOwner(this), assert);
    });

    test("cancelling while the uploaded markdown is resolved keeps the post intact", async function (assert) {
      optimizeFn = () => Promise.resolve();
      let markdownRequested = false;
      let resolveMarkdown;
      const markdown = new Promise((resolve) => (resolveMarkdown = resolve));
      withPluginApi((api) => {
        api.addComposerUploadMarkdownResolver(() => {
          markdownRequested = true;
          return markdown;
        });
      });

      await visit("/");
      await click("#create-topic");
      await fillIn(".d-editor-input", "A long post\n");

      const appEvents = getOwner(this).lookup("service:app-events");
      let uploadFinished = false;
      appEvents.one("composer:upload-success", () => (uploadFinished = true));
      appEvents.trigger("composer:add-files", createFile("avatar.png"));

      await waitUntil(() => markdownRequested);
      await click("#cancel-file-upload");
      resolveMarkdown("![avatar](upload://avatar.png)");
      await waitUntil(() => uploadFinished);

      assert
        .dom(".d-editor-input")
        .hasValue(
          "A long post\n",
          "the cancelled upload isn't inserted into the post"
        );
    });

    test("cancelling a later batch does not wait on files already uploading", async function (assert) {
      let stuckFileId;
      optimizeFn = (file) => {
        if (file.name === "stuck.png") {
          stuckFileId = file.id;
          return new Promise(() => {});
        }
        return Promise.resolve();
      };

      await visit("/");
      await click("#create-topic");
      await fillIn(".d-editor-input", "A long post\n");

      const appEvents = getOwner(this).lookup("service:app-events");
      const composer = getOwner(this).lookup("service:composer");
      const uploadsComplete = new Promise((resolve) =>
        appEvents.one("composer:all-uploads-complete", resolve)
      );
      let preprocessedBatches = 0;
      appEvents.on("composer:uploads-preprocessing-complete", () => {
        preprocessedBatches++;
      });

      appEvents.trigger("composer:add-files", createFile("avatar.png"));
      await waitUntil(() => preprocessedBatches === 1);
      appEvents.trigger("composer:add-files", createFile("stuck.png"));
      await waitUntil(() => stuckFileId);
      assert.true(
        composer.isProcessingUpload,
        "the second batch is processing"
      );

      appEvents.trigger("composer:cancel-upload", { fileId: stuckFileId });

      assert.false(
        composer.isProcessingUpload,
        "cancelling the stuck file ends processing while the first batch uploads"
      );
      assert.true(composer.isUploading, "the first batch is still uploading");

      await uploadsComplete;
      await settled();

      assert
        .dom(".d-editor-input")
        .hasValue(
          "A long post\n![avatar.PNG|690x320](upload://yoj8pf9DdIeHRRULyw7i57GAYdz.jpeg)\n",
          "the first batch is inserted and the cancelled file is not"
        );
    });
  }
);

acceptance(
  "Uppy Composer Attachment - Cancelling during processing - Rich Editor",
  function (needs) {
    needs.user({ "user_option.composition_mode": 1 });
    needs.pretender(pretender);
    needs.settings({ allow_uncategorized_topics: true });
    needs.hooks.beforeEach(() => {
      runParallel = true;
      registerTestOptimizer();
    });
    needs.hooks.afterEach(() => {
      uploadNumber = 1;
    });

    test("cancels a stuck upload and keeps the composer open", async function (assert) {
      optimizeFn = () => new Promise(() => {});

      await visit("/new-topic");

      const appEvents = getOwner(this).lookup("service:app-events");
      const composer = getOwner(this).lookup("service:composer");
      appEvents.trigger("composer:add-files", createFile("avatar.png"));

      await waitFor(".upload-placeholder.--image img");
      await waitUntil(() => composer.isProcessingUpload);
      assert
        .dom("#cancel-file-upload")
        .exists("the upload can be cancelled while it is processing");

      await click("#cancel-file-upload");

      assert
        .dom(".upload-placeholder")
        .doesNotExist("the placeholder is removed");
      assert.false(composer.isUploading, "the composer is no longer uploading");
      assert.false(
        composer.isProcessingUpload,
        "the composer is no longer processing"
      );
      assert.dom("#reply-control.open").exists("the composer stays open");
    });
  }
);

acceptance("Uppy Composer Attachment - Upload Error", function (needs) {
  needs.user();
  needs.pretender((server, helper) => {
    server.post("/uploads.json", () => {
      return helper.response(422, {
        success: false,
        errors: [
          "There was an error uploading the file, the gif was way too cool.",
        ],
      });
    });
  });
  needs.settings({
    simultaneous_uploads: 2,
    allow_uncategorized_topics: true,
  });

  test("should show an error message for the failed upload", async function (assert) {
    const consoleErrorStub = sinon.stub(console, "error");

    await visit("/");
    await click("#create-topic");
    await fillIn(".d-editor-input", "The image:\n");
    const appEvents = getOwner(this).lookup("service:app-events");
    const done = assert.async();

    appEvents.on("composer:upload-error", async () => {
      await settled();
      assert
        .dom(".dialog-body")
        .hasText(
          "There was an error uploading the file, the gif was way too cool.",
          "shows the error message from the server"
        );
      assert.true(
        consoleErrorStub.calledWithMatch("[Uppy]"),
        "Uppy logs the upload failure to the console"
      );

      await click(".dialog-footer .btn-primary");
      consoleErrorStub.restore();
      done();
    });

    const image = createFile("avatar.png");
    appEvents.trigger("composer:add-files", image);
  });
});

acceptance(
  "Uppy Composer Attachment - Multiple Upload Errors",
  function (needs) {
    needs.user();
    needs.pretender((server, helper) => {
      server.post("/uploads.json", () => {
        return helper.response(500, {
          success: false,
        });
      });
    });
    needs.settings({
      simultaneous_uploads: 2,
      allow_uncategorized_topics: true,
    });

    test("should show a consolidated message for multiple failed uploads", async function (assert) {
      const consoleErrorStub = silenceConsoleErrorsMatching("[Uppy]");

      await visit("/");
      await click("#create-topic");
      const appEvents = getOwner(this).lookup("service:app-events");
      const image = createFile("meme1.png");
      const image1 = createFile("meme2.png");

      appEvents.trigger("composer:add-files", [image, image1]);

      await waitFor(".dialog-body");
      assert
        .dom(".dialog-body")
        .hasText(
          "Sorry, there was an error uploading meme1.png and meme2.png. Please try again.",
          "shows a consolidated error dialog"
        );
      assert.true(
        consoleErrorStub.calledWithMatch("[Uppy]"),
        "Uppy logs the upload failures to the console"
      );

      await click(".dialog-footer .btn-primary");
      consoleErrorStub.restore();
    });
  }
);

acceptance("Uppy Composer Attachment - Upload Handler", function (needs) {
  needs.user();
  needs.pretender(pretender);
  needs.settings({
    simultaneous_uploads: 2,
    allow_uncategorized_topics: true,
  });
  needs.hooks.beforeEach(() => {
    withPluginApi((api) => {
      api.addComposerUploadHandler(["png"], (files) => {
        const file = files[0];
        const isNativeFile = file instanceof File ? "WAS" : "WAS NOT";
        dialog.alert(
          `This is an upload handler test for ${file.name}. The file ${isNativeFile} a native file object.`
        );
      });
    });
  });

  test("should use upload handler if the matching extension is used and a single file is uploaded", async function (assert) {
    await visit("/");
    await click("#create-topic");
    const image = createFile("handler-test.png");
    const appEvents = getOwner(this).lookup("service:app-events");
    const done = assert.async();

    appEvents.on("composer:uploads-aborted", async () => {
      await settled();
      assert
        .dom(".dialog-body")
        .hasText(
          "This is an upload handler test for handler-test.png. The file WAS a native file object.",
          "shows the dialog triggered by the upload handler"
        );
      await click(".dialog-footer .btn-primary");
      done();
    });

    appEvents.trigger("composer:add-files", [image]);
  });
});
