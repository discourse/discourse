import { run } from "@ember/runloop";
import { setupTest } from "ember-qunit";
import { module, test } from "qunit";
import sinon from "sinon";
import initializer from "discourse/instance-initializers/discourse-connect-popup-scroll";
import { SCROLL_KEY } from "discourse/services/discourse-connect-login-popup";
import { logIn } from "discourse/tests/helpers/qunit-helpers";

const transition = { to: { name: "discovery.latest" } };

module("Unit | Initializer | discourse-connect-popup-scroll", function (hooks) {
  setupTest(hooks);

  hooks.beforeEach(function () {
    logIn(this.owner);
    this.settings = this.owner.lookup("service:site-settings");
    this.settings.enable_discourse_connect = true;
    this.settings.discourse_connect_login_popup = true;
    this.router = this.owner.lookup("service:router");
    this.scroll = sinon.stub(window, "scrollTo");
    this.height = 2000;
    sinon.stub(document.documentElement, "scrollHeight").get(() => this.height);
    sinon.stub(window, "innerHeight").get(() => 800);
    sinon.stub(window, "ResizeObserver").callsFake((resize) => {
      this.resize = resize;
      return { observe() {}, disconnect() {} };
    });
    this.restore = (overrides) => {
      const position = {
        url: window.location.href,
        x: 0,
        y: 600,
        at: Date.now(),
        ...overrides,
      };
      sessionStorage.setItem(SCROLL_KEY, JSON.stringify(position));
      initializer.initialize(this.owner);
      run(() => this.router.trigger("routeDidChange", transition));
    };
  });

  hooks.afterEach(() => {
    sessionStorage.removeItem(SCROLL_KEY);
    sinon.restore();
  });

  test("disabled popup login leaves storage untouched", function (assert) {
    this.settings.discourse_connect_login_popup = false;
    this.restore();
    assert.notStrictEqual(sessionStorage.getItem(SCROLL_KEY), null);
    assert.true(this.scroll.notCalled);
  });

  test("discards stale positions and positions for another URL", function (assert) {
    this.restore({ at: Date.now() - 61_000 });
    assert.true(this.scroll.notCalled, "expired");
    this.restore({ url: `${window.location.href}?different` });
    assert.true(this.scroll.notCalled, "different URL");
    assert.strictEqual(sessionStorage.getItem(SCROLL_KEY), null);
  });

  test("waits for async content and stops after reaching the saved position", function (assert) {
    this.height = 800;
    this.restore();
    assert.true(this.scroll.notCalled, "page is not yet scrollable");
    this.height = 2000;
    sinon.stub(window, "scrollY").get(() => 600);
    this.resize();
    this.resize();
    assert.true(this.scroll.calledOnceWith(0, 600));
    assert.strictEqual(sessionStorage.getItem(SCROLL_KEY), null);
  });

  for (const [reason, cancel] of [
    ["user interaction", () => document.dispatchEvent(new Event("wheel"))],
    ["navigation", (router) => router.trigger("routeWillChange", transition)],
    ["timeout", () => sinon.clock.tick(5000)],
  ]) {
    test(`stops retrying after ${reason}`, function (assert) {
      sinon.useFakeTimers();
      this.height = 1200;
      this.restore();
      assert.true(
        this.scroll.calledOnceWith(0, 600),
        "tries the closest reachable position"
      );
      cancel(this.router);
      this.height = 2000;
      this.resize();
      assert.true(this.scroll.calledOnce, "does not steal scroll");
    });
  }
});
