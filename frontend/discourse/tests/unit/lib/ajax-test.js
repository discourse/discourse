import { createCache, getValue } from "@glimmer/tracking/primitives/cache";
import { setupTest } from "ember-qunit";
import { module, test } from "qunit";
import csrfToken from "discourse/instance-initializers/csrf-token";
import { ajax } from "discourse/lib/ajax";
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
});
