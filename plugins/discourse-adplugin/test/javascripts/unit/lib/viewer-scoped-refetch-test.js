import { destroy } from "@ember/destroyable";
import { run } from "@ember/runloop";
import { setupTest } from "ember-qunit";
import { module, test } from "qunit";
import sinon from "sinon";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import ViewerScopedRefetch from "discourse/plugins/discourse-adplugin/discourse/lib/viewer-scoped-refetch";

module("Unit | Lib | viewer-scoped-refetch", function (hooks) {
  setupTest(hooks);

  hooks.beforeEach(function () {
    this.clock = sinon.useFakeTimers({
      toFake: ["Date", "setTimeout", "clearTimeout"],
    });
    sinon.stub(Math, "random").returns(0.5);
    this.target = {};
    this.applied = [];
    this.requests = [];
    pretender.get("/ad_plugin/house_creatives", () => {
      return new Promise((resolve) => this.requests.push(resolve));
    });
    this.refetch = new ViewerScopedRefetch({
      target: this.target,
      url: "/ad_plugin/house_creatives",
      apply: (payload) => this.applied.push(payload),
      jitterMs: 100,
    });
  });

  hooks.afterEach(function () {
    run(() => destroy(this.target));
    this.clock.restore();
  });

  test("coalesces signals during a request and discards its stale response", async function (assert) {
    this.refetch.refetchSoon();
    await this.clock.tickAsync(100);

    this.refetch.refetchSoon();
    this.refetch.refetchSoon();
    await this.clock.tickAsync(100);
    assert.strictEqual(
      this.requests.length,
      1,
      "only one request is in flight"
    );

    this.requests[0](response({ version: "old" }));
    await this.clock.tickAsync(100);
    assert.deepEqual(this.applied, [], "the stale response is discarded");
    assert.strictEqual(
      this.requests.length,
      2,
      "one follow-up request is made"
    );

    this.requests[1](response({ version: "new" }));
    await this.clock.tickAsync(100);
    assert.deepEqual(
      this.applied,
      [{ version: "new" }],
      "the latest response is applied"
    );
  });

  test("invalidation discards an active response without refetching", async function (assert) {
    this.refetch.refetchSoon();
    await this.clock.tickAsync(100);
    this.refetch.refetchSoon();
    this.refetch.invalidate();

    this.requests[0](response({ version: "old" }));
    await this.clock.tickAsync(100);

    assert.deepEqual(this.applied, [], "the invalidated response is discarded");
    assert.strictEqual(this.requests.length, 1, "no follow-up request is made");
  });

  test("destroying the owner cancels a scheduled refetch", async function (assert) {
    this.refetch.refetchSoon();
    run(() => destroy(this.target));
    await this.clock.tickAsync(100);
    this.refetch.refetchSoon();
    await this.clock.tickAsync(100);

    assert.strictEqual(
      this.requests.length,
      0,
      "no requests start after teardown"
    );
  });

  test("destroying the owner discards an active response and queued refetch", async function (assert) {
    this.refetch.refetchSoon();
    await this.clock.tickAsync(100);
    this.refetch.refetchSoon();
    run(() => destroy(this.target));

    this.requests[0](response({ version: "old" }));
    await this.clock.tickAsync(100);

    assert.deepEqual(this.applied, [], "no payload is applied after teardown");
    assert.strictEqual(
      this.requests.length,
      1,
      "the queued refetch is cancelled"
    );
  });
});
