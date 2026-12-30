import { settled } from "@ember/test-helpers";
import { setupTest } from "ember-qunit";
import {
  load,
  LOADING_ONEBOX_CSS_CLASS,
  resetCache,
} from "pretty-text/oneboxer";
import { failedCache, localCache } from "pretty-text/oneboxer-cache";
import { module, test } from "qunit";
import { ajax } from "discourse/lib/ajax";

function loadOnebox(element) {
  return load({
    elem: element,
    refresh: false,
    ajax,
    synchronous: true,
    categoryId: 1,
    topicId: 1,
  });
}

module("Unit | Utility | oneboxer", function (hooks) {
  setupTest(hooks);

  test("load - failed onebox", async function (assert) {
    let element = document.createElement("A");
    element.setAttribute("href", "http://somebadurl.com");

    await loadOnebox(element);

    assert.true(
      failedCache["http://somebadurl.com"],
      "stores the url as failed in a cache"
    );
    assert.strictEqual(
      loadOnebox(element),
      undefined,
      "returns early for a failed cache"
    );
  });

  test("load - successful onebox", async function (assert) {
    let element = document.createElement("A");
    element.setAttribute("href", "http://somegoodurl.com");

    await loadOnebox(element);

    assert.true(
      localCache["http://somegoodurl.com"].outerHTML.includes(
        "Yet another collaboration tool"
      ),
      "stores the html of the onebox in a local cache"
    );
    assert.true(
      loadOnebox(element).includes("Yet another collaboration tool"),
      "returns the html from the cache"
    );
  });

  test("load - does not refetch a url an earlier queued entry resolved", async function (assert) {
    let requests = 0;
    const countingAjax = (...args) => {
      requests++;
      return ajax(...args);
    };

    for (let i = 0; i < 2; i++) {
      const element = document.createElement("A");
      element.setAttribute("href", "http://somegoodurl.com");
      load({ elem: element, refresh: false, ajax: countingAjax });
    }
    await settled();

    assert.strictEqual(requests, 1);
  });

  test("load - marks the element while the onebox loads", async function (assert) {
    const element = document.createElement("A");
    element.setAttribute("href", "http://somebadurl.com");
    const parent = document.createElement("DIV");
    parent.append(element);

    load({ elem: element, refresh: false, ajax });

    assert.true(element.classList.contains(LOADING_ONEBOX_CSS_CLASS));
    assert.strictEqual(
      load({ elem: element, refresh: false, ajax }),
      undefined,
      "skips an element that is already loading"
    );

    await settled();

    assert.false(element.classList.contains(LOADING_ONEBOX_CSS_CLASS));
    assert.strictEqual(element.dataset.oneboxLoaded, "");
  });

  test("load - skips an element that has loaded", function (assert) {
    let requests = 0;
    const element = document.createElement("A");
    element.setAttribute("href", "http://somegoodurl.com");
    element.dataset.oneboxLoaded = "true";

    const result = load({
      elem: element,
      ajax: () => requests++,
      synchronous: true,
    });

    assert.strictEqual(result, undefined);
    assert.strictEqual(requests, 0);
  });

  test("resetCache - empties both caches", async function (assert) {
    await loadOnebox(
      Object.assign(document.createElement("A"), {
        href: "http://somebadurl.com",
      })
    );
    await loadOnebox(
      Object.assign(document.createElement("A"), {
        href: "http://somegoodurl.com",
      })
    );

    resetCache();

    assert.deepEqual(failedCache, {});
    assert.deepEqual(localCache, {});
  });

  test("resetCache - cancels pending timers from multiple synchronous loads", async function (assert) {
    let earlierRequests = 0;
    const earlierAjax = (...args) => {
      earlierRequests++;
      return ajax(...args);
    };

    for (let i = 0; i < 2; i++) {
      const element = document.createElement("A");
      element.setAttribute("href", "http://somegoodurl.com");
      await load({
        elem: element,
        refresh: true,
        ajax: earlierAjax,
        synchronous: true,
        categoryId: 1,
        topicId: 1,
      });
    }

    resetCache();
    earlierRequests = 0;

    let laterRequests = 0;
    const laterAjax = (...args) => {
      laterRequests++;
      return ajax(...args);
    };
    const element = document.createElement("A");
    element.setAttribute("href", "http://somegoodurl.com");
    load({ elem: element, refresh: true, ajax: laterAjax });

    await settled();

    assert.strictEqual(
      earlierRequests,
      0,
      "does not invoke the ajax handler from earlier synchronous loads"
    );
    assert.strictEqual(
      laterRequests,
      1,
      "invokes the new ajax handler for the queued load"
    );
  });

  test("resetCache - ignores stale in-flight requests that resolve after reset", async function (assert) {
    let resolveEarlier;
    let earlierRequests = 0;
    const earlierAjax = () => {
      earlierRequests++;
      return new Promise((resolve) => {
        resolveEarlier = resolve;
      });
    };

    const staleElement = document.createElement("A");
    staleElement.setAttribute("href", "http://staleurl.com");
    const staleLoad = load({
      elem: staleElement,
      refresh: true,
      ajax: earlierAjax,
      synchronous: true,
      categoryId: 1,
      topicId: 1,
    });

    resetCache();

    let laterRequests = 0;
    const laterAjax = (...args) => {
      laterRequests++;
      return ajax(...args);
    };
    const nextElement = document.createElement("A");
    nextElement.setAttribute("href", "http://somegoodurl.com");
    load({ elem: nextElement, refresh: true, ajax: laterAjax });

    resolveEarlier("<aside class='onebox'>stale</aside>");
    await staleLoad;
    await settled();

    assert.strictEqual(
      earlierRequests,
      1,
      "does not reuse the stale ajax handler for loads queued after reset"
    );
    assert.strictEqual(
      laterRequests,
      1,
      "serves the queued load with its own ajax handler"
    );
    assert.strictEqual(
      localCache["http://staleurl.com"],
      undefined,
      "does not write stale results into the reset cache"
    );
  });
});
