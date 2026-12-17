import { getOwner } from "@ember/owner";
import { setupTest } from "ember-qunit";
import { module, test } from "qunit";
import sinon from "sinon";
import {
  allowsAttachments,
  allowsImages,
  authorizedExtensions,
  dialog,
  displayErrorForBulkUpload,
  displayErrorForUpload,
  getUploadMarkdown,
  isImage,
  rateLimitRetryOptions,
  validateUploadedFiles,
} from "discourse/lib/uploads";
import { TOO_MANY_REQUESTS } from "discourse/tests/helpers/create-pretender";
import I18n, { i18n } from "discourse-i18n";

const RETRY_AFTER_SECONDS = 1;
const TOO_LONG_TO_WAIT_SECONDS = 600;

function middlewareRateLimit(retryAfter = RETRY_AFTER_SECONDS) {
  const headers = {
    "Retry-After": String(retryAfter),
    "Content-Type": "text/plain",
  };

  return {
    status: TOO_MANY_REQUESTS,
    responseText:
      "Slow down, you're making too many requests.\n" +
      `Please retry again in ${retryAfter} seconds.\n`,
    getResponseHeader: (name) => headers[name],
  };
}

function controllerRateLimit(waitSeconds = RETRY_AFTER_SECONDS) {
  return {
    jqXHR: {
      status: TOO_MANY_REQUESTS,
      responseJSON: {
        errors: ["rate limited"],
        error_type: "rate_limit",
        extras: { wait_seconds: waitSeconds },
      },
    },
  };
}

module("Unit | Utility | uploads", function (hooks) {
  setupTest(hooks);

  hooks.beforeEach(function () {
    this.siteSettings = getOwner(this).lookup("service:site-settings");
    this.store = getOwner(this).lookup("service:store");
  });

  test("validateUploadedFiles", function (assert) {
    assert.false(
      validateUploadedFiles(null, { siteSettings: this.siteSettings }),
      "no files are invalid"
    );
    assert.false(
      validateUploadedFiles(undefined, { siteSettings: this.siteSettings }),
      "undefined files are invalid"
    );
    assert.false(
      validateUploadedFiles([], { siteSettings: this.siteSettings }),
      "empty array of files is invalid"
    );
  });

  test("uploading one file", function (assert) {
    sinon.stub(dialog, "alert");

    assert.false(
      validateUploadedFiles([1, 2], { siteSettings: this.siteSettings })
    );
    assert.true(dialog.alert.calledWith(i18n("post.errors.too_many_uploads")));
  });

  test("users who can't embed media cannot upload media", function (assert) {
    this.siteSettings.authorized_extensions = "png|mp4|mp3|txt";
    sinon.stub(dialog, "alert");
    const user = this.store.createRecord("user", { trust_level: 2 });

    for (const name of ["image.png", "clip.mp4", "song.mp3"]) {
      assert.false(
        validateUploadedFiles([{ name }], {
          user,
          siteSettings: this.siteSettings,
        }),
        `${name} is not valid`
      );
    }
    assert.true(
      dialog.alert.alwaysCalledWith(
        i18n("post.errors.media_upload_not_allowed")
      )
    );

    assert.true(
      validateUploadedFiles([{ name: "roman.txt" }], {
        user,
        siteSettings: this.siteSettings,
      }),
      "attachments are valid"
    );
  });

  test("new user cannot upload images", function (assert) {
    this.siteSettings.newuser_max_embedded_media = 0;
    sinon.stub(dialog, "alert");

    assert.false(
      validateUploadedFiles([{ name: "image.png" }], {
        user: this.store.createRecord("user", { can_embed_media: true }),
        siteSettings: this.siteSettings,
      }),
      "the upload is not valid"
    );
    assert.true(
      dialog.alert.calledWith(
        i18n("post.errors.image_upload_not_allowed_for_new_user")
      ),
      "the alert is called"
    );
  });

  test("new user can upload images if allowed", function (assert) {
    this.siteSettings.newuser_max_embedded_media = 1;
    this.siteSettings.default_trust_level = 0;
    sinon.stub(dialog, "alert");

    assert.true(
      validateUploadedFiles([{ name: "image.png" }], {
        user: this.store.createRecord("user", { can_embed_media: true }),
        siteSettings: this.siteSettings,
      })
    );
  });

  test("TL1 can upload images", function (assert) {
    this.siteSettings.newuser_max_embedded_media = 0;
    sinon.stub(dialog, "alert");

    assert.true(
      validateUploadedFiles([{ name: "image.png" }], {
        user: this.store.createRecord("user", {
          trust_level: 1,
          can_embed_media: true,
        }),
        siteSettings: this.siteSettings,
      })
    );
  });

  test("new user cannot upload attachments", function (assert) {
    this.siteSettings.newuser_max_attachments = 0;
    sinon.stub(dialog, "alert");

    assert.false(
      validateUploadedFiles([{ name: "roman.txt" }], {
        user: this.store.createRecord("user"),
        siteSettings: this.siteSettings,
      })
    );
    assert.true(
      dialog.alert.calledWith(
        i18n("post.errors.attachment_upload_not_allowed_for_new_user")
      )
    );
  });

  test("ensures an authorized upload", function (assert) {
    sinon.stub(dialog, "alert");
    assert.false(
      validateUploadedFiles([{ name: "unauthorized.html" }], {
        siteSettings: this.siteSettings,
      })
    );
    assert.true(
      dialog.alert.calledWith(
        i18n("post.errors.upload_not_authorized", {
          authorized_extensions: authorizedExtensions(
            false,
            this.siteSettings
          ).join(", "),
        })
      )
    );
  });

  test("skipping validation works", function (assert) {
    const files = [{ name: "backup.tar.gz" }];
    sinon.stub(dialog, "alert");

    assert.false(
      validateUploadedFiles(files, {
        skipValidation: false,
        siteSettings: this.siteSettings,
      })
    );
    assert.true(
      validateUploadedFiles(files, {
        skipValidation: true,
        siteSettings: this.siteSettings,
      })
    );
  });

  test("shows error message when no extensions are authorized", function (assert) {
    this.siteSettings.authorized_extensions = "";
    this.siteSettings.authorized_extensions_for_staff = "";

    sinon.stub(dialog, "alert");
    assert.false(
      validateUploadedFiles([{ name: "test.jpg" }], {
        user: this.store.createRecord("user"),
        siteSettings: this.siteSettings,
      })
    );
    assert.true(
      dialog.alert.calledWith(i18n("post.errors.no_uploads_authorized"))
    );
  });

  test("shows error message when no extensions are authorized for staff", function (assert) {
    this.siteSettings.authorized_extensions = "";
    this.siteSettings.authorized_extensions_for_staff = "";

    sinon.stub(dialog, "alert");
    assert.false(
      validateUploadedFiles([{ name: "test.jpg" }], {
        user: this.store.createRecord("user", { staff: true }),
        siteSettings: this.siteSettings,
      })
    );
    assert.true(
      dialog.alert.calledWith(i18n("post.errors.no_uploads_authorized"))
    );
  });

  test("staff can upload anything in PM", function (assert) {
    const files = [{ name: "some.docx" }];
    this.siteSettings.authorized_extensions = "jpeg";
    sinon.stub(dialog, "alert");

    let user = this.store.createRecord("user", { moderator: true });
    assert.false(
      validateUploadedFiles(files, { user, siteSettings: this.siteSettings })
    );
    assert.true(
      validateUploadedFiles(files, {
        isPrivateMessage: true,
        allowStaffToUploadAnyFileInPm: true,
        siteSettings: this.siteSettings,
        user,
      })
    );
  });

  const imageSize = 10 * 1024;

  const dummyBlob = function () {
    const BlobBuilder =
      window.BlobBuilder ||
      window.WebKitBlobBuilder ||
      window.MozBlobBuilder ||
      window.MSBlobBuilder;
    if (BlobBuilder) {
      let bb = new BlobBuilder();
      bb.append([new Int8Array(imageSize)]);
      return bb.getBlob("image/png");
    } else {
      return new Blob([new Int8Array(imageSize)], { type: "image/png" });
    }
  };

  test("allows valid uploads to go through", function (assert) {
    sinon.stub(dialog, "alert");

    let user = this.store.createRecord("user", {
      trust_level: 1,
      can_embed_media: true,
    });

    // image
    let image = { name: "image.png", size: imageSize };
    assert.true(
      validateUploadedFiles([image], { user, siteSettings: this.siteSettings })
    );
    // pasted image
    let pastedImage = dummyBlob();
    assert.true(
      validateUploadedFiles([pastedImage], {
        user,
        siteSettings: this.siteSettings,
      })
    );

    assert.false(dialog.alert.calledOnce);
  });

  test("isImage", function (assert) {
    ["png", "webp", "jpg", "jpeg", "gif", "ico", "avif"].forEach(
      (extension) => {
        let image = "image." + extension;
        assert.true(isImage(image), image + " is recognized as an image");
        assert.true(
          isImage("http://foo.bar/path/to/" + image),
          image + " is recognized as an image"
        );
      }
    );
    assert.false(isImage("file.txt"));
    assert.false(isImage("http://foo.bar/path/to/file.txt"));
    assert.false(isImage(""));
  });

  test("allowsImages", function (assert) {
    this.siteSettings.authorized_extensions = "jpg|jpeg|gif";
    assert.true(allowsImages(false, this.siteSettings), "works");

    this.siteSettings.authorized_extensions = ".jpg|.jpeg|.gif";
    assert.true(
      allowsImages(false, this.siteSettings),
      "works with old extensions syntax"
    );

    this.siteSettings.authorized_extensions = "txt|pdf|*";
    assert.true(
      allowsImages(false, this.siteSettings),
      "images are allowed when all extensions are allowed"
    );

    this.siteSettings.authorized_extensions = "json|jpg|pdf|txt";
    assert.true(
      allowsImages(false, this.siteSettings),
      "images are allowed when at least one extension is an image extension"
    );
  });

  test("allowsAttachments", function (assert) {
    this.siteSettings.authorized_extensions = "jpg|jpeg|gif";
    assert.false(
      allowsAttachments(false, this.siteSettings),
      "no attachments allowed by default"
    );

    this.siteSettings.authorized_extensions = "jpg|jpeg|gif|*";
    assert.true(
      allowsAttachments(false, this.siteSettings),
      "attachments are allowed when all extensions are allowed"
    );

    this.siteSettings.authorized_extensions = "jpg|jpeg|gif|pdf";
    assert.true(
      allowsAttachments(false, this.siteSettings),
      "attachments are allowed when at least one extension is not an image extension"
    );

    this.siteSettings.authorized_extensions = ".jpg|.jpeg|.gif|.pdf";
    assert.true(
      allowsAttachments(false, this.siteSettings),
      "works with old extensions syntax"
    );
  });

  function testUploadMarkdown(filename, opts = {}) {
    return getUploadMarkdown(
      Object.assign(
        {
          original_filename: filename,
          filesize: 42,
          thumbnail_width: 100,
          thumbnail_height: 200,
          url: "/uploads/123/abcdef.ext",
        },
        opts
      )
    );
  }

  test("getUploadMarkdown", function (assert) {
    assert.strictEqual(
      testUploadMarkdown("lolcat.gif"),
      "![lolcat|100x200](/uploads/123/abcdef.ext)"
    );
    assert.strictEqual(
      testUploadMarkdown("[foo|bar].png"),
      "![foobar|100x200](/uploads/123/abcdef.ext)"
    );
    assert.strictEqual(
      testUploadMarkdown("file name with space.png"),
      "![file name with space|100x200](/uploads/123/abcdef.ext)"
    );

    assert.strictEqual(
      testUploadMarkdown("image.file.name.with.dots.png"),
      "![image.file.name.with.dots|100x200](/uploads/123/abcdef.ext)"
    );

    const short_url = "uploads://asdaasd.ext";

    assert.strictEqual(
      testUploadMarkdown("important.txt", { short_url }),
      `[important.txt|attachment](${short_url}) (42 Bytes)`
    );

    assert.strictEqual(
      testUploadMarkdown("_test_file_.txt", { short_url }),
      `[_test_file_.txt|attachment](${short_url}) (42 Bytes)`
    );

    assert.strictEqual(
      testUploadMarkdown("[foo|bar].txt", { short_url }),
      `[foobar.txt|attachment](${short_url}) (42 Bytes)`
    );
  });

  test("getUploadMarkdown - replaces GUID in image alt text on iOS", function (assert) {
    assert.strictEqual(
      testUploadMarkdown("8F2B469B-6B2C-4213-BC68-57B4876365A0.jpeg"),
      "![8F2B469B-6B2C-4213-BC68-57B4876365A0|100x200](/uploads/123/abcdef.ext)"
    );

    const capabilities = getOwner(this).lookup("service:capabilities");
    sinon.stub(capabilities, "isIOS").get(() => true);
    assert.strictEqual(
      testUploadMarkdown("8F2B469B-6B2C-4213-BC68-57B4876365A0.jpeg"),
      "![image|100x200](/uploads/123/abcdef.ext)"
    );
  });

  test("displayErrorForUpload - video too large while videos have a limit of their own", function (assert) {
    sinon.stub(dialog, "alert");
    displayErrorForUpload(
      { jqXHR: { status: 413, responseJSON: {} } },
      {
        max_attachment_size_kb: 4096,
        max_image_size_kb: 4096,
        video_platform_enabled: true,
        video_max_size_kb: 204800,
      },
      "clip.mp4"
    );
    assert.true(
      dialog.alert.calledWith(
        i18n("post.errors.file_too_large_humanized", {
          max_size: I18n.toHumanSize(204800 * 1024),
        })
      ),
      "the alert names the limit for videos"
    );
  });

  test("displayErrorForUpload - non-backup tar.gz file too large", function (assert) {
    sinon.stub(dialog, "alert");
    displayErrorForUpload(
      {
        jqXHR: {
          status: 413,
          responseJSON: {
            message: i18n("post.errors.file_too_large_humanized"),
          },
        },
      },
      { max_attachment_size_kb: 4096, max_image_size_kb: 4096 },
      "non-backup-tar-gz-file.tar.gz"
    );
    assert.true(
      dialog.alert.calledWith(
        i18n("post.errors.file_too_large_humanized", {
          max_size: I18n.toHumanSize(4096 * 1024),
        })
      ),
      "the alert is called"
    );
  });

  test("displayErrorForUpload - backup file too large", function (assert) {
    sinon.stub(dialog, "alert");
    displayErrorForUpload(
      {
        jqXHR: {
          status: 413,
          responseJSON: { message: i18n("post.errors.backup_too_large") },
        },
      },
      { max_attachment_size_kb: 4096, max_image_size_kb: 4096 },
      "backup-2023-09-07-092329-v20230728055813.tar.gz"
    );
    assert.true(
      dialog.alert.calledWith(i18n("post.errors.backup_too_large")),
      "the alert is called"
    );
  });

  test("displayErrorForUpload - jquery file upload - jqXHR present", function (assert) {
    sinon.stub(dialog, "alert");
    displayErrorForUpload(
      {
        jqXHR: { status: 422, responseJSON: { message: "upload failed" } },
      },
      { max_attachment_size_kb: 1024, max_image_size_kb: 1024 },
      "test.png"
    );
    assert.true(
      dialog.alert.calledWith("upload failed"),
      "the alert is called"
    );
  });

  test("displayErrorForUpload - jquery file upload - jqXHR missing, errors present", function (assert) {
    sinon.stub(dialog, "alert");
    displayErrorForUpload(
      {
        errors: ["upload failed"],
      },
      { max_attachment_size_kb: 1024, max_image_size_kb: 1024 },
      "test.png"
    );
    assert.true(
      dialog.alert.calledWith("upload failed"),
      "the alert is called"
    );
  });

  test("displayErrorForUpload - jquery file upload - no errors", function (assert) {
    sinon.stub(dialog, "alert");
    displayErrorForUpload(
      {},
      {
        max_attachment_size_kb: 1024,
        max_image_size_kb: 1024,
      },
      "test.png"
    );
    assert.true(
      dialog.alert.calledWith(
        i18n("post.errors.upload", { file_name: "test.png" })
      ),
      "the alert is called"
    );
  });

  test("displayErrorForUpload - uppy - with response status and body", function (assert) {
    sinon.stub(dialog, "alert");
    displayErrorForUpload(
      {
        status: 422,
        responseText: JSON.stringify({ message: "upload failed" }),
      },
      "test.png",
      { max_attachment_size_kb: 1024, max_image_size_kb: 1024 }
    );
    assert.true(
      dialog.alert.calledWith("upload failed"),
      "the alert is called"
    );
  });

  test("displayErrorForUpload - rate limits report the advertised wait", function (assert) {
    sinon.stub(dialog, "alert");

    const chunked = new Error("Non 2xx");
    chunked.source = middlewareRateLimit();

    displayErrorForUpload(middlewareRateLimit(), {}, "test.png");
    displayErrorForUpload(chunked, {}, "backup.tar.gz");
    displayErrorForUpload(controllerRateLimit(30), {}, "test.png");

    assert.deepEqual(
      dialog.alert.args.flat(),
      [
        i18n("too_many_requests", { count: RETRY_AFTER_SECONDS }),
        i18n("too_many_requests", { count: RETRY_AFTER_SECONDS }),
        i18n("too_many_requests", { count: 30 }),
      ],
      "the wait comes from Retry-After, error.source, then extras.wait_seconds"
    );
  });

  test("displayErrorForBulkUpload - one rate limited file speaks for the batch", function (assert) {
    sinon.stub(dialog, "alert");
    displayErrorForBulkUpload([
      { data: { status: 422 }, fileName: "a.png" },
      { data: middlewareRateLimit(), fileName: "b.png" },
    ]);
    assert.true(
      dialog.alert.calledWith(
        i18n("too_many_requests", { count: RETRY_AFTER_SECONDS })
      ),
      "the actionable rate limit wins over the list of file names"
    );
  });

  test("displayErrorForBulkUpload - falls back to the file names", function (assert) {
    sinon.stub(dialog, "alert");
    displayErrorForBulkUpload([
      { data: { status: 422 }, fileName: "a.png" },
      { data: { status: 422 }, fileName: "b.png" },
    ]);
    assert.true(
      dialog.alert.calledWith(
        i18n("post.errors.upload", { file_name: "a.png and b.png" })
      ),
      "the alert is called"
    );
  });

  test("rateLimitRetryOptions - only retries a rate limit worth waiting for", function (assert) {
    assert.true(
      rateLimitRetryOptions.shouldRetry(middlewareRateLimit()),
      "a 429 is retried"
    );
    assert.false(
      rateLimitRetryOptions.shouldRetry({ status: 422 }),
      "a 422 is not retried"
    );
    assert.false(
      rateLimitRetryOptions.shouldRetry(
        middlewareRateLimit(TOO_LONG_TO_WAIT_SECONDS)
      ),
      "a 429 that asks for a very long wait fails fast instead"
    );
  });

  test("rateLimitRetryOptions - waits out Retry-After before retrying", async function (assert) {
    const startedAt = Date.now();
    await rateLimitRetryOptions.onAfterResponse(middlewareRateLimit(), 0);

    assert.true(
      Date.now() - startedAt >= RETRY_AFTER_SECONDS * 1000,
      "the retry is delayed by Retry-After, not by uppy's fixed sub-second ladder"
    );
  });

  test("rateLimitRetryOptions - never waits when there is nothing left to wait for", async function (assert) {
    const startedAt = Date.now();

    await rateLimitRetryOptions.onAfterResponse(
      middlewareRateLimit(),
      rateLimitRetryOptions.retries
    );
    await rateLimitRetryOptions.onAfterResponse({ status: 200 }, 0);

    assert.true(
      Date.now() - startedAt < RETRY_AFTER_SECONDS * 1000,
      "an exhausted retry budget and a successful response both report immediately"
    );
  });
});
