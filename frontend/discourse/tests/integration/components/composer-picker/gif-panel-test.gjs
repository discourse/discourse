import { click, fillIn, render, settled, waitFor } from "@ember/test-helpers";
import { module, test } from "qunit";
import sinon from "sinon";
import GifPanel from "discourse/components/composer-picker/gif-panel";
import { forceMobile, resetMobile } from "discourse/lib/mobile";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";

function fetchResponse(body) {
  return { ok: true, status: 200, json: async () => body };
}

const PARROT = {
  title: "party parrot",
  media_formats: {
    gif: { url: "https://klipy.example/parrot.gif", dims: [200, 150] },
  },
};

module("Integration | Component | ComposerPicker | GifPanel", function (hooks) {
  setupRenderingTest(hooks);

  hooks.beforeEach(function () {
    this.siteSettings.enable_gifs = true;
    this.siteSettings.klipy_file_detail = "gif";

    this.fetchStub = sinon.stub(window, "fetch").callsFake(async (url) => {
      if (url.includes("/gifs/categories")) {
        return fetchResponse({ tags: [] });
      }
      return fetchResponse({ results: [PARROT], next: "" });
    });
  });

  hooks.afterEach(function () {
    resetMobile();
  });

  test("typing a query searches through the backend and renders results", async function (assert) {
    await render(<template><GifPanel @context="topic" /></template>);

    await fillIn(".gif-panel__filter input", "parrot");

    const searchCall = this.fetchStub
      .getCalls()
      .find((c) => c.args[0].includes("/gifs/search"));

    assert.true(
      searchCall?.args[0].includes("q=parrot"),
      "queries the backend endpoint with the typed term"
    );
    assert
      .dom(".gif-panel .gifs-result")
      .exists({ count: 1 }, "renders the returned GIF");
  });

  test("picking a result forwards the gif markup to onSelect", async function (assert) {
    let received;
    const onSelect = (value) => (received = value);

    await render(
      <template><GifPanel @context="topic" @onSelect={{onSelect}} /></template>
    );

    await fillIn(".gif-panel__filter input", "parrot");
    await click(".gif-panel .gifs-result");

    assert.strictEqual(
      received,
      "\n![party parrot|200x150](https://klipy.example/parrot.gif)\n",
      "onSelect receives the gif markdown"
    );
  });

  test("browses featured categories and searches the selected category", async function (assert) {
    this.fetchStub.callsFake(async (url) => {
      if (url.includes("/gifs/categories")) {
        return fetchResponse({
          tags: [
            {
              name: "Party",
              image: "/images/d-logo-sketch.png",
              searchterm: "party",
            },
          ],
        });
      }
      return fetchResponse({ results: [PARROT], next: "" });
    });

    await render(<template><GifPanel @context="topic" /></template>);
    await waitFor(".gif-panel .gifs-result--category");

    assert
      .dom(".gif-panel .gifs-result__category-label")
      .hasText("Party", "renders the featured category");

    await click(".gif-panel .gifs-result--category");

    assert
      .dom(".gif-panel__filter input")
      .hasValue("party", "searches for the selected category");
    assert
      .dom(".gif-panel .gifs-result__img")
      .hasAttribute(
        "alt",
        "party parrot",
        "renders the category's search results"
      );
  });

  test("clear keeps late search results out of the picker", async function (assert) {
    let resolveSearch;
    this.fetchStub.callsFake((url) => {
      if (url.includes("/gifs/categories")) {
        return Promise.resolve(fetchResponse({ tags: [] }));
      }
      return new Promise((resolve) => (resolveSearch = resolve));
    });

    await render(<template><GifPanel @context="topic" /></template>);
    await fillIn(".gif-panel__filter input", "parrot");
    await click(".gif-panel__filter .filter-input-clear-btn");
    resolveSearch(fetchResponse({ results: [PARROT], next: "next-page" }));
    await settled();

    assert.dom(".gif-panel__filter input").hasValue("");
    assert.dom(".gif-panel .gifs-result").doesNotExist();
    assert.dom(".gif-panel__no-results").exists();
  });

  test("shows a spinner instead of the no-results state while searching", async function (assert) {
    let resolveSearch;
    this.fetchStub.callsFake((url) => {
      if (url.includes("/gifs/categories")) {
        return Promise.resolve(fetchResponse({ tags: [] }));
      }
      return new Promise((resolve) => (resolveSearch = resolve));
    });

    await render(<template><GifPanel @context="topic" /></template>);
    await fillIn(".gif-panel__filter input", "parrot");

    assert.dom(".gif-panel__loading").exists();
    assert.dom(".gif-panel__no-results").doesNotExist();

    resolveSearch(fetchResponse({ results: [], next: "" }));
    await settled();

    assert.dom(".gif-panel__loading").doesNotExist();
    assert.dom(".gif-panel__no-results").exists();
  });

  test("offers a close button on mobile, where it fills the screen", async function (assert) {
    const close = sinon.spy();

    await render(
      <template><GifPanel @close={{close}} @context="topic" /></template>
    );

    assert.dom(".gif-panel__close-btn").doesNotExist();

    forceMobile();
    await render(
      <template><GifPanel @close={{close}} @context="topic" /></template>
    );
    await click(".gif-panel__close-btn");

    assert.true(close.calledOnce);
  });

  test("shows the no-results state when the search is empty", async function (assert) {
    this.fetchStub.callsFake(async (url) => {
      if (url.includes("/gifs/categories")) {
        return fetchResponse({ tags: [] });
      }
      return fetchResponse({ results: [], next: "" });
    });

    await render(<template><GifPanel @context="topic" /></template>);
    await fillIn(".gif-panel__filter input", "nothingmatches");

    assert
      .dom(".gif-panel__no-results")
      .exists("renders the no-results message");
  });
});
