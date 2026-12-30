import { createCache, getValue } from "@glimmer/tracking/primitives/cache";
import { setupTest } from "ember-qunit";
import { module, test } from "qunit";
import csrfToken from "discourse/instance-initializers/csrf-token";
import { ajax } from "discourse/lib/ajax";
import { setPrefix } from "discourse/lib/get-url";
import pretender, { response } from "discourse/tests/helpers/create-pretender";

const INTERNAL_SERVER_ERROR = 500;

module("Unit | Lib | ajax", function (hooks) {
  setupTest(hooks);

  test("rejects when the CSRF token request fails", async function (assert) {
    pretender.get("/session/csrf", () => response(INTERNAL_SERVER_ERROR, {}));

    const error = await ajax("/posts", { type: "POST" }).then(
      () => "resolved",
      (rejection) => rejection
    );

    assert.strictEqual(
      error.jqXHR.status,
      INTERNAL_SERVER_ERROR,
      "the promise settles with the CSRF failure"
    );
  });

  test("aborting before the CSRF token resolves does not throw", async function (assert) {
    assert.expect(0);
    pretender.get("/session/csrf", () => response({ csrf: "csrf-token" }));
    pretender.post("/posts", () => response({}));

    const promise = ajax("/posts", { type: "POST" });

    promise.abort();

    await promise;
  });

  test("a tracked computation that sends a request does not depend on the CSRF token", async function (assert) {
    pretender.get("/posts.json", () => response({}));
    csrfToken.initialize(this.owner);

    try {
      const cache = createCache(() => ajax("/posts.json"));
      const request = getValue(cache);

      this.owner.lookup("service:session").set("csrfToken", "refreshed");

      assert.strictEqual(
        getValue(cache),
        request,
        "refreshing the token does not send the request again"
      );

      await request;
    } finally {
      csrfToken.teardown();
    }
  });

  module("paths the browser would rewrite", function (nestedHooks) {
    nestedHooks.beforeEach(function () {
      this.requestedUrls = () =>
        [...pretender.handledRequests, ...pretender.unhandledRequests].map(
          (request) => request.url
        );
    });

    for (const path of [
      "/items/../admin",
      "/items/./admin",
      "/items/..",
      "/items/..?page=1",
      "/items/..#details",
      "/items/%2e%2E/admin",
      "/items/.%2e/admin",
      "/items/..\\admin",
      "/items/.\t./admin",
      "/items/%2\ne./admin",
      "/items/.. ",
      "/items/..\u0000",
      `${window.location.origin}/items/../admin`,
      `${window.location.origin.toUpperCase()}/items/../admin`,
      "//localhost/items/../admin",
      "../admin",
      "/items/x\\..",
      "/items/100%",
      "%2Fitems/../../admin",
      "//example.com/items",
      "/\t/example.com/items",
      `${window.location.origin}//example.com/items`,
    ]) {
      test(`refuses ${JSON.stringify(path)}`, async function (assert) {
        const promise = ajax(path, { type: "POST" });

        promise.abort();

        await assert.rejects(
          promise,
          (error) => Boolean(error.jqXHR),
          "the promise rejects like a failed request"
        );
        assert.deepEqual(this.requestedUrls(), [], "nothing is sent");
      });
    }

    for (const path of [
      "/items/v1.2",
      "/items/...",
      "/items/..name",
      "/items/a%2F..%2Fb",
      "/items/jos\u00e9 smith",
      "/items?path=/a/../b\\c",
      `${window.location.origin}/items/v1.2`,
      "/items/a:b",
    ]) {
      test(`sends ${JSON.stringify(path)}`, async function (assert) {
        pretender.get("/items", () => response({ sent: true }));
        pretender.get("/items/:name", () => response({ sent: true }));

        assert.deepEqual(await ajax(path), { sent: true }, "it is requested");
      });
    }

    for (const url of [
      "https://example.com/items/v1.2",
      "HTTPS://example.com/items/v1.2",
    ]) {
      test(`sends ${url} to the other site`, async function (assert) {
        pretender.get("https://example.com/items/v1.2", () =>
          response({ sent: true })
        );

        assert.deepEqual(await ajax(url), { sent: true });
        assert.deepEqual(this.requestedUrls(), [url]);
      });
    }

    for (const name of ["items", " ../admin", "http:../admin"]) {
      test(`keeps ${JSON.stringify(name)} under the page's directory`, async function (assert) {
        const base = document.createElement("base");
        base.href = "/current/page";
        document.head.prepend(base);

        try {
          await ajax(name, { dataType: "text" }).catch(() => {});
        } finally {
          base.remove();
        }

        assert.deepEqual(this.requestedUrls(), [`/current/${name}`]);
      });
    }

    test("does not depend on the page URL", async function (assert) {
      pretender.get("/items/v1.2", () => response({ sent: true }));
      const base = document.createElement("base");
      const { protocol, host } = window.location;
      base.href = `${protocol}//user:password@${host}/a%2F..%2F../b/`;
      document.head.prepend(base);

      try {
        assert.deepEqual(await ajax("/items/v1.2"), { sent: true });
      } finally {
        base.remove();
      }
    });

    for (const [url, expected] of [
      ["?page=2", "/current/page?page=2"],
      ["#details", "/current/page?tab=1"],
    ]) {
      test(`keeps ${JSON.stringify(url)} on the page's path`, async function (assert) {
        const base = document.createElement("base");
        base.href = "/current/page?tab=1";
        document.head.prepend(base);

        try {
          await ajax(url, { dataType: "text" }).catch(() => {});
        } finally {
          base.remove();
        }

        assert.deepEqual(this.requestedUrls(), [expected]);
      });
    }

    test("ignores a second URL in the options", async function (assert) {
      const url = "/items/../admin";
      const base = document.createElement("base");
      base.href = "/current/page";
      document.head.prepend(base);

      try {
        await ajax("", { url, dataType: "text" }).catch(() => {});
      } finally {
        base.remove();
      }

      assert.deepEqual(this.requestedUrls(), ["/current/page"]);
    });

    test("checks paths under a subfolder", async function (assert) {
      setPrefix("/forum");
      pretender.get("/forum/items/v1.2", () => response({ sent: true }));

      assert.deepEqual(
        await ajax("/items/v1.2"),
        { sent: true },
        "the prefixed path is requested"
      );
      await assert.rejects(
        ajax("/../admin"),
        (error) => Boolean(error.jqXHR),
        "leaving the subfolder is refused"
      );
      assert.deepEqual(this.requestedUrls(), ["/forum/items/v1.2"]);
    });
  });
});
