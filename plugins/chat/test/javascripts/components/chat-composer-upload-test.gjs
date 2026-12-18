import { tracked } from "@glimmer/tracking";
import {
  clearRender,
  click,
  render,
  settled,
  waitFor,
} from "@ember/test-helpers";
import { module, test } from "qunit";
import sinon from "sinon";
import { restoreBaseUri, setupURL } from "discourse/lib/get-url";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import { PNG_BYTES, WEBM_BYTES } from "discourse/tests/helpers/media-fixtures";
import { createFile } from "discourse/tests/helpers/qunit-helpers";
import { i18n } from "discourse-i18n";
import ChatComposerUpload from "discourse/plugins/chat/discourse/components/chat-composer-upload";

module("Component | ChatComposerUpload", function (hooks) {
  setupRenderingTest(hooks);

  test("file - uploading in progress", async function (assert) {
    this.upload = {
      progress: 50,
      extension: ".pdf",
      fileName: "test.pdf",
    };

    await render(
      <template><ChatComposerUpload @upload={{this.upload}} /></template>
    );

    assert.dom(".upload-progress[value='50']").exists();
    assert.dom(".uploading").hasText(i18n("uploading"));
  });

  test("image - uploading in progress", async function (assert) {
    this.upload = {
      extension: ".png",
      progress: 78,
      fileName: "test.png",
    };

    await render(
      <template><ChatComposerUpload @upload={{this.upload}} /></template>
    );

    assert.dom(".d-icon-far-image").exists();
    assert.dom(".upload-progress[value='78']").exists();
    assert.dom(".uploading").hasText(i18n("uploading"));
  });

  test("image - uploading in progress with local file previews it", async function (assert) {
    this.upload = {
      extension: ".png",
      progress: 78,
      fileName: "test.png",
      data: createFile("test.png", "image/png", PNG_BYTES),
    };

    await render(
      <template><ChatComposerUpload @upload={{this.upload}} /></template>
    );

    assert.dom(".chat-composer-upload--with-preview").exists();
    assert.dom("img.preview-img").hasAttribute("src", /^blob:/);
    assert.dom(".file-name").doesNotExist();
    assert.dom(".upload-progress[value='78']").exists();
  });

  test("image - revokes the local preview url on teardown", async function (assert) {
    const revoke = sinon.spy(URL, "revokeObjectURL");
    this.upload = {
      extension: ".png",
      progress: 10,
      fileName: "test.png",
      data: createFile("test.png", "image/png", PNG_BYTES),
    };

    await render(
      <template><ChatComposerUpload @upload={{this.upload}} /></template>
    );

    const src = document.querySelector("img.preview-img").getAttribute("src");
    await clearRender();

    assert.true(revoke.calledOnceWith(src));
  });

  test("video - uploading in progress with local file previews it", async function (assert) {
    this.upload = {
      extension: ".webm",
      progress: 20,
      fileName: "clip.webm",
      data: createFile("clip.webm", "video/webm", WEBM_BYTES),
    };

    await render(
      <template><ChatComposerUpload @upload={{this.upload}} /></template>
    );

    assert
      .dom(".chat-composer-upload--video.chat-composer-upload--with-preview")
      .exists();
    assert.dom("video.preview-video").hasAttribute("src", /^blob:/);
    assert.dom(".preview-video__badge").exists();
    assert.dom(".upload-progress[value='20']").exists();
  });

  test("video - uploading in progress without local file", async function (assert) {
    this.upload = {
      extension: ".mp4",
      progress: 20,
      fileName: "clip.mp4",
    };

    await render(
      <template><ChatComposerUpload @upload={{this.upload}} /></template>
    );

    assert.dom(".d-icon-file-video").exists();
    assert.dom(".file-name").hasText("clip.mp4");
  });

  test("video - upload complete", async function (assert) {
    this.upload = {
      original_filename: "clip.mp4",
      extension: "mp4",
      url: "/uploads/clip.mp4",
    };

    await render(
      <template>
        <ChatComposerUpload @isDone={{true}} @upload={{this.upload}} />
      </template>
    );

    assert
      .dom("video.preview-video")
      .hasAttribute("src", /^\/uploads\/clip\.mp4/);
    assert.dom(".file-name").doesNotExist();
    assert.dom(".extension-pill").doesNotExist();
  });

  test("image - falls back to the icon when the preview cannot be decoded", async function (assert) {
    this.upload = {
      extension: ".heic",
      progress: 10,
      fileName: "photo.heic",
      data: createFile("photo.heic", "image/heic"),
    };

    await render(
      <template><ChatComposerUpload @upload={{this.upload}} /></template>
    );

    await waitFor(".d-icon-far-image");

    assert.dom("img.preview-img").doesNotExist();
    assert.dom(".d-icon-far-image").exists();
    assert.dom(".file-name").hasText("photo.heic");
  });

  test("registers its preview and asks to open it when clicked", async function (assert) {
    const unregister = sinon.spy();
    const registerPreview = sinon.stub().returns(unregister);
    const onPreview = sinon.spy();
    const upload = {
      original_filename: "photo.png",
      extension: "png",
      url: "/images/avatar.png",
    };

    await render(
      <template>
        <ChatComposerUpload
          @isDone={{true}}
          @onPreview={{onPreview}}
          @registerPreview={{registerPreview}}
          @upload={{upload}}
        />
      </template>
    );

    assert.true(
      registerPreview.calledOnceWith({
        type: "image",
        element: document.querySelector("img.preview-img"),
        alt: "photo.png",
      })
    );
    assert
      .dom(".chat-composer-upload__preview-btn")
      .hasAria("label", i18n("chat.preview_upload", { filename: "photo.png" }));

    await click(".chat-composer-upload__preview-btn");
    assert.true(onPreview.calledOnce);

    await clearRender();
    assert.true(unregister.calledOnce, "unregisters when removed");
  });

  test("image - preprocessing upload in progress", async function (assert) {
    this.upload = {
      extension: ".png",
      progress: 78,
      fileName: "test.png",
      processing: true,
    };

    await render(
      <template><ChatComposerUpload @upload={{this.upload}} /></template>
    );

    assert.dom(".processing").hasText(i18n("processing"));
  });

  test("file - upload complete", async function (assert) {
    this.upload = {
      type: ".pdf",
      original_filename: "some file.pdf",
      extension: "pdf",
    };

    await render(
      <template>
        <ChatComposerUpload @isDone={{true}} @upload={{this.upload}} />
      </template>
    );

    assert.dom(".d-icon-file-lines").exists();
    assert.dom(".file-name").hasText("some file.pdf");
    assert.dom(".extension-pill").hasText("pdf");
  });

  test("image - upload complete", async function (assert) {
    this.upload = {
      type: ".png",
      original_filename: "bar_image.png",
      extension: "png",
      url: "/images/avatar.png",
    };

    await render(
      <template>
        <ChatComposerUpload @isDone={{true}} @upload={{this.upload}} />
      </template>
    );

    assert.dom("img.preview-img[src='/images/avatar.png']").exists();
  });

  test("image - upload complete uses CDN in preview", async function (assert) {
    // a CDN host that doesn't resolve fires the img error handler, removing the preview
    const cdn = window.location.origin;

    try {
      setupURL(cdn, "http://test.local", "", { snapshot: true });

      this.upload = {
        type: ".png",
        original_filename: "bar_image.png",
        extension: "png",
        url: "/images/avatar.png",
      };

      await render(
        <template>
          <ChatComposerUpload @isDone={{true}} @upload={{this.upload}} />
        </template>
      );

      assert
        .dom("img.preview-img")
        .hasAttribute("src", `${cdn}/images/avatar.png`);
    } finally {
      restoreBaseUri();
    }
  });

  test("audio - uploading in progress", async function (assert) {
    this.upload = {
      extension: "weba",
      fileName: "voice-message.weba",
      progress: 60,
    };

    await render(
      <template><ChatComposerUpload @upload={{this.upload}} /></template>
    );

    assert.dom(".d-icon-file-audio").exists("the audio file icon is shown");
    assert
      .dom(".upload-progress[value='60']")
      .exists("the recording upload progress is shown");
  });

  test("audio - upload complete", async function (assert) {
    this.upload = {
      extension: "weba",
      original_filename: "voice-message.weba",
      audio_duration_ms: 2000,
      audio_waveform: Array(40).fill(1),
      audio_waveform_version: 1,
      url: "/uploads/voice-message.weba",
    };

    await render(
      <template>
        <ChatComposerUpload @isDone={{true}} @upload={{this.upload}} />
      </template>
    );

    assert
      .dom(".chat-audio-player")
      .exists("the completed recording can be previewed");
    assert
      .dom(".chat-composer-upload")
      .hasClass("--voice-draft", "the upload uses the voice layout");
    assert
      .dom(".chat-composer-upload .data")
      .doesNotExist("redundant file metadata is omitted");
  });

  test("shows ordinary audio as a file", async function (assert) {
    const upload = {
      original_filename: "interview.mp3",
      url: "/uploads/interview.mp3",
    };
    await render(
      <template>
        <ChatComposerUpload @isDone={{true}} @upload={{upload}} />
      </template>
    );
    assert.dom(".chat-audio-player").doesNotExist();
    assert.dom(".d-icon-file-audio").exists();
    assert.dom(".file-name").hasText("interview.mp3");
  });

  test("keeps native playback and retry for a recording without a waveform", async function (assert) {
    let retried = false;
    const onRetry = () => (retried = true);
    const state = tracked({
      isDone: false,
      isRecording: true,
      upload: {
        data: new Blob(["voice"], { type: "audio/webm" }),
        fileName: "voice-message.weba",
      },
    });
    const meta = { audio_duration_ms: 2000 };

    await render(
      <template>
        <ChatComposerUpload
          @isDone={{state.value.isDone}}
          @isRecording={{state.value.isRecording}}
          @meta={{meta}}
          @onRetry={{unless state.value.isDone onRetry}}
          @upload={{state.value.upload}}
        />
      </template>
    );

    assert
      .dom(".chat-audio-player")
      .doesNotExist(
        "no empty waveform player is rendered without waveform data"
      );
    assert
      .dom("audio.chat-audio-upload[controls][src^='blob:']")
      .exists("the failed recording stays locally playable with native audio");
    assert
      .dom(".chat-composer-upload__retry")
      .exists("the retry control remains available");

    await click(".chat-composer-upload__retry");
    assert.true(retried, "clicking retry invokes the callback");

    state.value = {
      isDone: true,
      isRecording: undefined,
      upload: {
        original_filename: "voice-message.weba",
        url: "/uploads/voice-message.weba",
        audio_duration_ms: 2000,
      },
    };
    await settled();

    assert
      .dom("audio.chat-audio-upload[controls][src^='blob:']")
      .exists("the local audio player stays mounted when the upload finishes");
  });

  test("removing completed upload", async function (assert) {
    let uploadRemoved = false;
    const removeUpload = () => {
      uploadRemoved = true;
    };
    const upload = {
      type: ".png",
      original_filename: "bar_image.png",
      extension: "png",
      short_path: "/images/avatar.png",
    };

    await render(
      <template>
        <ChatComposerUpload
          @isDone={{true}}
          @onCancel={{fn removeUpload upload}}
          @upload={{upload}}
        />
      </template>
    );

    await click(".chat-composer-upload__remove-btn");
    assert.true(uploadRemoved);
  });

  test("cancelling in progress upload", async function (assert) {
    let uploadRemoved = false;
    const removeUpload = () => {
      uploadRemoved = true;
    };
    const upload = {
      type: ".png",
      original_filename: "bar_image.png",
      extension: "png",
      short_path: "/images/avatar.png",
    };

    await render(
      <template>
        <ChatComposerUpload
          @onCancel={{fn removeUpload upload}}
          @upload={{upload}}
        />
      </template>
    );

    await click(".chat-composer-upload__remove-btn");
    assert.true(uploadRemoved);
  });
});
