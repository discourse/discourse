import { trustHTML } from "@ember/template";
import { click, render } from "@ember/test-helpers";
import { module, test } from "qunit";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import DDecoratedHtml, {
  applyHtmlDecorators,
  NULL_HELPER,
} from "discourse/ui-kit/d-decorated-html";
import LazyVideo from "discourse/plugins/discourse-lazy-videos/discourse/components/lazy-video";

module("Component | LazyVideo", function (hooks) {
  setupRenderingTest(hooks);

  this.attributes = {
    url: "https://www.youtube.com/watch?v=kPRA0W1kECg&list=RDkPRA0W1kECg",
    thumbnail: "thumbnail.jpeg",
    title: "15 Sorting Algorithms in 6 Minutes",
    providerName: "youtube",
    id: "kPRA0W1kECg",
    listId: "RDkPRA0W1kECg",
    dominantColor: "00ffff",
    startTime: 234,
  };

  test("displays the correct video title", async function (assert) {
    await render(
      <template><LazyVideo @videoAttributes={{this.attributes}} /></template>
    );

    assert.dom(".title-link").hasText(this.attributes.title);
  });

  test("uses the correct video start time", async function (assert) {
    await render(
      <template><LazyVideo @videoAttributes={{this.attributes}} /></template>
    );

    assert.dom(".youtube-onebox").hasAttribute("data-video-start-time", "234");
  });

  test("preserves the YouTube playlist", async function (assert) {
    await render(
      <template><LazyVideo @videoAttributes={{this.attributes}} /></template>
    );

    assert
      .dom(".youtube-onebox")
      .hasAttribute(
        "data-video-list-id",
        this.attributes.listId,
        "the playlist ID is retained on the lazy video"
      );

    await click(".video-thumbnail.youtube");

    assert
      .dom(".lazy-video-container.video-loaded iframe")
      .hasAttribute(
        "src",
        "https://www.youtube.com/embed/kPRA0W1kECg?autoplay=1&rel=0&list=RDkPRA0W1kECg&start=234",
        "the loaded iframe includes the playlist ID"
      );
  });

  test("displays the correct provider icon", async function (assert) {
    await render(
      <template><LazyVideo @videoAttributes={{this.attributes}} /></template>
    );

    assert.dom(".icon.youtube-icon").exists();
  });

  test("uses the dominant color from the dom", async function (assert) {
    await render(
      <template><LazyVideo @videoAttributes={{this.attributes}} /></template>
    );

    assert
      .dom(".video-thumbnail")
      .hasAttribute("style", "background-color: #00ffff;");
  });

  test("loads the iframe when clicked", async function (assert) {
    await render(
      <template><LazyVideo @videoAttributes={{this.attributes}} /></template>
    );
    assert.dom(".lazy-video-container.video-loaded").doesNotExist();

    await click(".video-thumbnail.youtube");
    assert.dom(".lazy-video-container.video-loaded iframe").exists();
  });

  test("accepts an optional onLoadedVideo callback function", async function (assert) {
    let foo = 1;
    const onLoadedVideo = () => (foo = 2);

    await render(
      <template>
        <LazyVideo
          @onLoadedVideo={{onLoadedVideo}}
          @videoAttributes={{this.attributes}}
        />
      </template>
    );
    assert.strictEqual(foo, 1);

    await click(".video-thumbnail.youtube");
    assert.strictEqual(foo, 2);
  });

  test("reuses a module-level component reference across decorateCookedElement calls", function (assert) {
    this.siteSettings.lazy_youtube_enabled = true;

    const makeCooked = (videoId) => {
      const cooked = document.createElement("div");
      cooked.className = "cooked";
      cooked.innerHTML = `<div class="youtube-onebox lazy-video-container" data-video-id="${videoId}" data-video-title="Video ${videoId}" data-provider-name="youtube"><a href="https://www.youtube.com/watch?v=${videoId}"><img src="thumb.jpg" /></a></div>`;
      return cooked;
    };

    const renderedComponents = [];
    const helper = {
      getModel: () => null,
      renderGlimmer(_el, component, data) {
        renderedComponents.push({ component, data });
      },
    };

    applyHtmlDecorators(makeCooked("abc123"), helper);
    applyHtmlDecorators(makeCooked("def456"), helper);

    assert.strictEqual(
      renderedComponents.length,
      2,
      "each lazy video container invokes renderGlimmer"
    );
    assert.strictEqual(
      renderedComponents[0].component,
      renderedComponents[1].component,
      "reuses the same module-level component reference instead of creating an inline template per post"
    );
    assert.strictEqual(renderedComponents[0].data.param.id, "abc123");
    assert.strictEqual(renderedComponents[1].data.param.id, "def456");
  });

  test("leaves the video link in place when the context cannot render components", function (assert) {
    this.siteSettings.lazy_youtube_enabled = true;

    const cooked = document.createElement("div");
    cooked.className = "cooked";
    cooked.innerHTML = `<div class="youtube-onebox lazy-video-container" data-video-id="abc123" data-video-title="Video" data-provider-name="youtube"><a class="video-thumbnail" href="https://www.youtube.com/watch?v=abc123"><img src="thumb.jpg" /></a></div>`;

    applyHtmlDecorators(cooked, NULL_HELPER);

    assert.dom(".lazy-video-container a.video-thumbnail", cooked).exists();
    assert.dom("iframe", cooked).doesNotExist();
  });

  test("plays videos in cooked content decorated outside the post stream", async function (assert) {
    this.siteSettings.lazy_youtube_enabled = true;
    const html = trustHTML(`
      <div class="youtube-onebox lazy-video-container" data-video-id="kPRA0W1kECg" data-video-title="15 Sorting Algorithms in 6 Minutes" data-video-start-time="" data-video-list-id="" data-provider-name="youtube">
        <a href="https://www.youtube.com/watch?v=kPRA0W1kECg" target="_blank" class="video-thumbnail">
          <img class="youtube-thumbnail" src="thumbnail.jpeg" title="15 Sorting Algorithms in 6 Minutes">
        </a>
      </div>
    `);

    await render(
      <template><DDecoratedHtml @className="cooked" @html={{html}} /></template>
    );

    assert
      .dom(".cooked > .lazy-video-wrapper")
      .exists("replaces the thumbnail with the player");
    assert.strictEqual(
      document.querySelector(".lazy-video-wrapper").tagName,
      "DIV",
      "wraps the player in a div, which may contain block content"
    );
    assert.dom(".cooked iframe").doesNotExist("loads nothing until clicked");

    await click(".lazy-video-wrapper .video-thumbnail");

    assert
      .dom(".cooked .lazy-video-container.video-loaded iframe")
      .exists("mounts the video when the thumbnail is clicked");
  });
});
