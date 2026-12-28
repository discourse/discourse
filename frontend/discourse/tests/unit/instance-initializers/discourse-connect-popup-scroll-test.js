import { destroy } from "@ember/destroyable";
import { run } from "@ember/runloop";
import { module, test } from "qunit";
import sinon from "sinon";
import initializer from "discourse/instance-initializers/discourse-connect-popup-scroll";
import { SCROLL_KEY } from "discourse/services/discourse-connect-login-popup";

module("Unit | Initializer | discourse-connect-popup-scroll", function (hooks) {
  hooks.beforeEach(function () {
    this.settings = {
      enable_discourse_connect: true,
      discourse_connect_login_popup: true,
    };
    this.clock = sinon.useFakeTimers();
    this.height = 2000;
    sinon.stub(document.documentElement, "scrollHeight").get(() => this.height);
    sinon.stub(window, "innerHeight").get(() => 800);
    this.observer = { observe: sinon.stub(), disconnect: sinon.stub() };
    sinon.stub(window, "ResizeObserver").callsFake((callback) => {
      this.resize = callback;
      return this.observer;
    });
    this.router = { one: sinon.stub(), on: sinon.stub(), off: sinon.stub() };
    this.owner = {
      lookup: (name) =>
        ({
          "service:site-settings": this.settings,
          "service:current-user": { id: 1 },
          "service:router": this.router,
        })[name],
    };
    this.scrollY = 0;
    sinon.stub(window, "scrollY").get(() => this.scrollY);
    this.scroll = sinon.stub(window, "scrollTo").callsFake((x, y) => {
      this.scrollY = Math.min(y, this.height - 800);
    });
    this.position = { url: window.location.href, x: 0, y: 600, at: Date.now() };
    this.restore = () => {
      sessionStorage.setItem(SCROLL_KEY, JSON.stringify(this.position));
      initializer.initialize(this.owner);
      run(() => this.router.one.firstCall.args[1]());
    };
  });

  hooks.afterEach(function () {
    run(() => destroy(this.owner));
    sessionStorage.removeItem(SCROLL_KEY);
    sinon.restore();
  });

  test("disabled settings do not access storage", function (assert) {
    const read = sinon.spy(Storage.prototype, "getItem");
    this.settings.discourse_connect_login_popup = false;
    initializer.initialize(this.owner);
    assert.true(read.notCalled);
    assert.true(this.router.one.notCalled);
  });

  test("restores once after rendering the same authenticated URL", function (assert) {
    this.restore();
    assert.true(this.scroll.calledOnceWith(0, 600));
    assert.strictEqual(sessionStorage.getItem(SCROLL_KEY), null);
  });

  test("does not restore stale positions", function (assert) {
    this.position.at -= 61_000;
    this.restore();
    assert.true(this.scroll.notCalled);
  });

  test("does not restore on a different URL", function (assert) {
    this.position.url += "?different";
    this.restore();
    assert.true(this.scroll.notCalled);
  });
  test("waits for async content to make the position reachable, then disconnects", function (assert) {
    this.height = 800;
    this.restore();
    assert.true(this.scroll.notCalled, "does not restore into a short page");
    this.height = 1450;
    this.resize();
    assert.true(this.scroll.calledOnceWith(0, 600));
    assert.true(this.observer.disconnect.calledOnce);
    this.resize();
    assert.true(this.scroll.calledOnce, "never steals scroll again");
  });

  test("keeps the closest reachable position if authenticated layout is shorter", function (assert) {
    this.height = 1348;
    this.restore();
    assert.strictEqual(this.scrollY, 548);
    assert.true(
      this.observer.disconnect.notCalled,
      "still permits later content to grow"
    );
    this.clock.tick(5000);
    assert.true(this.observer.disconnect.calledOnce);
  });

  for (const cancellation of ["interaction", "navigation", "timeout"]) {
    test(`stops waiting on ${cancellation}`, function (assert) {
      this.height = 800;
      this.restore();
      if (cancellation === "interaction") {
        document.dispatchEvent(new Event("wheel"));
      } else if (cancellation === "navigation") {
        this.router.on.firstCall.args[1]();
      } else {
        this.clock.tick(5000);
      }
      this.height = 1450;
      this.resize();
      assert.true(this.scroll.notCalled);
      assert.true(this.observer.disconnect.calledOnce);
    });
  }
});
