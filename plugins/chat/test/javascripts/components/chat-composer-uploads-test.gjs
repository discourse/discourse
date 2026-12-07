import {
  click,
  find,
  render,
  settled,
  triggerKeyEvent,
  waitFor,
  waitUntil,
} from "@ember/test-helpers";
import { module, test } from "qunit";
import sinon from "sinon";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender from "discourse/tests/helpers/create-pretender";
import { PNG_BYTES, WEBM_BYTES } from "discourse/tests/helpers/media-fixtures";
import {
  createFile,
  silenceConsoleErrorsMatching,
} from "discourse/tests/helpers/qunit-helpers";
import ChatComposerUploads from "discourse/plugins/chat/discourse/components/chat-composer-uploads";

const fakeUpload = {
  type: ".png",
  extension: "png",
  name: "myfile.png",
  short_path: "/images/avatar.png",
};

const mockUploadResponse = {
  extension: "jpeg",
  filesize: 126177,
  height: 800,
  human_filesize: "123 KB",
  id: 202,
  original_filename: "avatar.PNG.jpg",
  retain_hours: null,
  short_path: "/images/avatar.png",
  short_url: "upload://yoj8pf9DdIeHRRULyw7i57GAYdz.jpeg",
  thumbnail_height: 320,
  thumbnail_width: 690,
  url: "/images/avatar.png",
  width: 1920,
};

function setupUploadPretender() {
  pretender.post(
    "/uploads.json",
    () => {
      return [200, { "Content-Type": "application/json" }, mockUploadResponse];
    },
    500 // this delay is important to slow down the uploads a bit so we can click elements in the UI like the cancel button
  );
}

module("Component | ChatComposerUploads", function (hooks) {
  setupRenderingTest(hooks);

  hooks.afterEach(async function () {
    if (document.querySelector(".pswp")) {
      await triggerKeyEvent(".pswp", "keydown", "Escape");
      await waitUntil(() => !document.querySelector(".pswp"));
    }
  });

  test("opens previewed uploads in a lightbox from the clicked one", async function (assert) {
    // decodable media, so only the broken image falls back to the icon
    const videoUrl = URL.createObjectURL(
      new Blob([WEBM_BYTES], { type: "video/webm" })
    );
    const brokenImageUrl = URL.createObjectURL(
      new Blob(["not an image"], { type: "image/png" })
    );
    this.existingUploads = [
      {
        original_filename: "photo.png",
        extension: "png",
        url: "/images/avatar.png",
      },
      {
        original_filename: "broken.png",
        extension: "png",
        url: brokenImageUrl,
      },
      { original_filename: "clip.webm", extension: "webm", url: videoUrl },
    ];

    try {
      await render(
        <template>
          <ChatComposerUploads
            @existingUploads={{this.existingUploads}}
            @fileUploadElementId="chat-widget-uploader"
          />
        </template>
      );
      await waitUntil(
        () =>
          document.querySelectorAll(".chat-composer-upload__preview-btn")
            .length === 2
      );

      await click(
        ".chat-composer-upload--video .chat-composer-upload__preview-btn"
      );
      await waitFor(".pswp--open");

      assert
        .dom(".pswp__counter", document.body)
        .hasText("2 / 2", "skips the broken image and opens at the video");
      assert
        .dom(
          ".pswp__item[aria-hidden='false'] video.pswp__video",
          document.body
        )
        .hasAttribute("src", new RegExp(`^${videoUrl}`));
      assert.dom(".pswp__caption-title", document.body).hasText("clip.webm");
    } finally {
      URL.revokeObjectURL(videoUrl);
      URL.revokeObjectURL(brokenImageUrl);
    }
  });

  test("an upload that finishes keeps its slide while the lightbox is open", async function (assert) {
    setupUploadPretender();
    const revoke = sinon.spy(URL, "revokeObjectURL");

    await render(
      <template>
        <ChatComposerUploads @fileUploadElementId="chat-widget-uploader" />
      </template>
    );

    this.container
      .lookup("service:app-events")
      .trigger(
        "upload-mixin:chat-composer-uploader:add-files",
        createFile("avatar.png", "image/png", PNG_BYTES)
      );
    await waitFor(".chat-composer-upload--in-progress .preview-img");
    const tileUrl = document
      .querySelector(".chat-composer-upload--in-progress .preview-img")
      .getAttribute("src");

    await click(
      ".chat-composer-upload--in-progress .chat-composer-upload__preview-btn"
    );
    await waitFor(".pswp--open");
    const slideUrl = window.pswp.currSlide.data.src;
    assert.true(slideUrl.startsWith("blob:"), "shows the unfinished file");
    assert.notStrictEqual(slideUrl, tileUrl, "uses its own link to it");

    await waitFor(
      ".chat-composer-upload:not(.chat-composer-upload--in-progress)",
      {
        timeout: 5000,
      }
    );
    assert.true(
      revoke.calledWith(tileUrl),
      "the finished tile releases its link"
    );
    assert.false(revoke.calledWith(slideUrl), "the lightbox keeps its own");

    await triggerKeyEvent(".pswp", "keydown", "Escape");
    await waitUntil(() => revoke.calledWith(slideUrl));
    assert.true(
      revoke.calledWith(slideUrl),
      "released once the lightbox closes"
    );
  });

  test("loading uploads from an outside source (e.g. draft or editing message)", async function (assert) {
    this.existingUploads = [fakeUpload];

    await render(
      <template>
        <ChatComposerUploads
          @existingUploads={{this.existingUploads}}
          @fileUploadElementId="chat-widget-uploader"
        />
      </template>
    );

    assert.dom(".chat-composer-upload").exists({ count: 1 });
  });

  test("registers an API for adding files", async function (assert) {
    silenceConsoleErrorsMatching("[Uppy]");
    setupUploadPretender();
    this.siteSettings.authorized_extensions += "|weba";
    this.registerApi = (api) => (this.uploadApi = api);

    await render(
      <template>
        <ChatComposerUploads
          @fileUploadElementId="chat-widget-uploader"
          @onRegisterApi={{this.registerApi}}
        />
      </template>
    );

    assert.strictEqual(
      typeof this.uploadApi.addFiles,
      "function",
      "the parent can hand recorded files to the uploader"
    );
    const addedFileIds = await this.uploadApi.addFiles([
      new File(["voice"], "voice.weba"),
    ]);
    assert.strictEqual(
      addedFileIds.length,
      1,
      "the API reports the file Uppy accepted"
    );
    assert.strictEqual(typeof addedFileIds[0], "string");

    await waitFor(".chat-composer-upload");
    await click(".chat-composer-upload__remove-btn");
  });

  test("keeps the playable local file and its position when the upload completes", async function (assert) {
    const filename = "voice.wav";
    const { promise, resolve } = Promise.withResolvers();
    pretender.post(
      "/uploads.json",
      (request) => {
        resolve(request);
        return [
          200,
          { "Content-Type": "application/json" },
          {
            ...mockUploadResponse,
            original_filename: filename,
            extension: "wav",
          },
        ];
      },
      true
    );
    this.siteSettings.authorized_extensions += "|wav";
    let api;
    const register = (value) => (api = value);
    await render(
      <template>
        <ChatComposerUploads
          @fileUploadElementId="chat-widget-uploader"
          @onRegisterApi={{register}}
        />
      </template>
    );
    // Two seconds of mono PCM silence at 8 kHz.
    const header = Uint8Array.from(
      atob("UklGRqQ+AABXQVZFZm10IBAAAAABAAEAQB8AAEAfAAABAAgAZGF0YYA+AAA="),
      (char) => char.charCodeAt(0)
    );
    const file = new File([header, new Uint8Array(16000).fill(128)], filename, {
      type: "audio/wav",
    });
    await api.addFiles([file], {
      meta: {
        audio_duration_ms: 2000,
        audio_waveform: btoa("x".repeat(40)),
        audio_waveform_version: 1,
      },
    });
    const request = await promise;
    try {
      await waitFor(".chat-audio-player__media");
      const audio = find(".chat-audio-player__media");
      const localUrl = audio.src;
      assert.true(localUrl.startsWith("blob:"));
      assert.dom(".upload-progress").exists();
      assert.dom(".chat-audio-player").hasClass("--voice-message");
      // Synthetic browser events cannot grant user activation for audio playback.
      audio.preload = "metadata";
      audio.load();
      await waitUntil(() => audio.duration === 2);
      audio.currentTime = 0.75;
      await waitUntil(() => !audio.seeking);
      const pause = sinon.spy(audio, "pause");
      pretender.resolve(request);
      await settled();
      assert.dom(".upload-progress").doesNotExist();
      assert.strictEqual(find(".chat-audio-player__media"), audio);
      assert.strictEqual(audio.src, localUrl);
      assert.strictEqual(audio.currentTime, 0.75);
      assert.false(pause.called);
    } finally {
      if (
        pretender.requestReferences.some((entry) => entry.request === request)
      ) {
        pretender.resolve(request);
      }
    }
  });

  test("upload starts and completes", async function (assert) {
    setupUploadPretender();
    this.onUploadChanged = () => {};

    await render(
      <template>
        <ChatComposerUploads
          @fileUploadElementId="chat-widget-uploader"
          @onUploadChanged={{this.onUploadChanged}}
        />
      </template>
    );

    const done = assert.async();
    this.appEvents = this.container.lookup("service:app-events");
    this.appEvents.on(
      "upload-mixin:chat-composer-uploader:upload-success",
      (fileName, upload) => {
        assert.strictEqual(fileName, "avatar.png");
        assert.deepEqual(upload, mockUploadResponse);
        done();
      }
    );
    this.appEvents.trigger(
      "upload-mixin:chat-composer-uploader:add-files",
      createFile("avatar.png")
    );

    await waitFor(".chat-composer-upload");

    assert.dom(".chat-composer-upload").exists({ count: 1 });
  });

  test("removing a completed upload", async function (assert) {
    this.changedUploads = null;
    this.onUploadChanged = () => {};

    this.existingUploads = [fakeUpload];

    await render(
      <template>
        <ChatComposerUploads
          @existingUploads={{this.existingUploads}}
          @fileUploadElementId="chat-widget-uploader"
          @onUploadChanged={{this.onUploadChanged}}
        />
      </template>
    );

    assert.dom(".chat-composer-upload").exists({ count: 1 });

    await click(".chat-composer-upload__remove-btn");

    assert.dom(".chat-composer-upload").exists({ count: 0 });
  });

  test("cancelling in progress upload", async function (assert) {
    silenceConsoleErrorsMatching("[Uppy]");
    setupUploadPretender();

    const onUploadChanged = () => {};

    await render(
      <template>
        <ChatComposerUploads
          @fileUploadElementId="chat-widget-uploader"
          @onUploadChanged={{onUploadChanged}}
        />
      </template>
    );

    const image = createFile("avatar.png");
    const done = assert.async();
    this.appEvents = this.container.lookup("service:app-events");

    this.appEvents.on(
      `upload-mixin:chat-composer-uploader:upload-cancelled`,
      (fileId) => {
        assert.true(
          fileId.includes("chat-composer-uploader-avatar/"),
          "upload was cancelled"
        );
        done();
      }
    );

    this.appEvents.trigger(
      "upload-mixin:chat-composer-uploader:add-files",
      image
    );

    await waitFor(".chat-composer-upload");
    assert.dom(".chat-composer-upload").exists({ count: 1 });

    await click(".chat-composer-upload__remove-btn");
    assert.dom(".chat-composer-upload").doesNotExist();
  });
});
