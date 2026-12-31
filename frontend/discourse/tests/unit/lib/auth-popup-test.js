import { setupTest } from "ember-qunit";
import { module, test } from "qunit";
import sinon from "sinon";
import callbackInitializer from "discourse/instance-initializers/embed-signin-popup-callback";
import AuthPopup, { AUTH_POPUP_CHANNEL } from "discourse/lib/auth-popup";
import pretender, { response } from "discourse/tests/helpers/create-pretender";

module("Unit | Lib | auth-popup", function (hooks) {
  setupTest(hooks);

  hooks.beforeEach(function () {
    this.clock = sinon.useFakeTimers();
    this.channel = { close: sinon.stub(), postMessage: sinon.stub() };
    this.broadcast = sinon
      .stub(window, "BroadcastChannel")
      .returns(this.channel);
    this.window = {
      closed: false,
      close: sinon.stub(),
      focus: sinon.stub(),
      location: { replace: sinon.stub() },
    };
    this.open = sinon.stub(window, "open").returns(this.window);
    this.success = sinon.stub();
    sinon.stub(document, "hasFocus").returns(false);
    this.popup = new AuthPopup();
    this.start = (cancelOnReturn = false) => {
      this.popup.open("about:blank", {
        onSuccess: this.success,
        cancelOnReturn,
      });
      this.popup.navigate("/session/sso");
    };
    pretender.get("/session/current.json", () => response(404, {}));
  });

  hooks.afterEach(function () {
    this.popup.stop();
    sinon.restore();
  });

  test("blocked windows do not start timers", function (assert) {
    this.open.returns(null);
    assert.false(this.popup.open("/login"));
    assert.strictEqual(this.clock.countTimers(), 0);
  });

  test("isolates the opener and focuses repeated clicks", function (assert) {
    this.start();
    this.popup.open("/login");
    assert.strictEqual(this.window.opener, null);
    assert.true(this.open.calledOnce);
    assert.true(this.window.focus.calledOnce);
  });

  test("verifies the session even with a severed window handle", async function (assert) {
    this.start();
    this.window.closed = true;
    await this.clock.tickAsync(3010);
    assert.true(this.success.notCalled);
    pretender.get("/session/current.json", () =>
      response({ current_user: { id: 1 } })
    );
    await this.clock.tickAsync(3010);
    assert.true(this.success.calledOnce);
    assert.true(this.window.close.calledOnce);
    const requests = pretender.handledRequests.length;
    await this.clock.tickAsync(6000);
    assert.strictEqual(pretender.handledRequests.length, requests);
  });

  test("returning to the parent stops polling but permits a COOP completion on focus", async function (assert) {
    this.start(true);
    this.window.closed = true;
    window.dispatchEvent(new Event("focus"));
    await this.clock.tickAsync(1010);
    const requests = pretender.handledRequests.length;
    assert.true(this.success.notCalled);
    await this.clock.tickAsync(9000);
    assert.strictEqual(
      pretender.handledRequests.length,
      requests,
      "no regular polling after cancellation"
    );
    pretender.get("/session/current.json", () => response({}));
    window.dispatchEvent(new Event("focus"));
    await this.clock.tickAsync(1010);
    assert.true(
      this.success.calledOnce,
      "a detached popup can still complete on return"
    );
  });

  test("closed popup with an already-focused parent stops regular polling", async function (assert) {
    document.hasFocus.returns(true);
    this.start(true);
    this.window.closed = true;
    await this.clock.tickAsync(3010);
    const requests = pretender.handledRequests.length;
    await this.clock.tickAsync(6000);
    assert.strictEqual(pretender.handledRequests.length, requests);
    assert.true(this.success.notCalled);
  });

  test("late successful requests cannot complete a stopped attempt", async function (assert) {
    pretender.get("/session/current.json", () => response({}), 1000);
    this.start();
    await this.clock.tickAsync(3001);
    this.popup.stop();
    this.start();
    await this.clock.tickAsync(1010);
    assert.true(this.success.notCalled);
  });

  test("timeout closes the window and clears polling", async function (assert) {
    const timeout = sinon.stub();
    this.popup.open("/login", { onTimeout: timeout });
    this.popup.startPolling();
    await this.clock.tickAsync(300_010);
    assert.true(timeout.calledOnce);
    assert.true(this.window.close.calledOnce);
    assert.strictEqual(this.clock.countTimers(), 0);
  });

  test("a session response after a non-closing timeout cannot complete the attempt", async function (assert) {
    const timeout = sinon.stub();
    this.popup.open("/login", {
      onSuccess: this.success,
      onTimeout: timeout,
      closeOnTimeout: false,
    });
    await this.clock.tickAsync(296_000);
    pretender.get("/session/current.json", () => response({}), 2000);
    this.popup.startPolling();
    await this.clock.tickAsync(4000);
    assert.true(timeout.calledOnce, "the attempt times out during the request");
    await this.clock.tickAsync(1010);
    assert.true(
      this.success.notCalled,
      "the late response cannot log in the parent"
    );
    assert.true(this.window.close.notCalled, "the provider remains open");
    assert.strictEqual(this.clock.countTimers(), 0, "polling remains stopped");
  });

  for (const completion of ["stop", "success"]) {
    test(`non-closing timeout policy still closes on ${completion}`, async function (assert) {
      this.popup.open("/login", {
        onSuccess: this.success,
        closeOnTimeout: false,
      });
      this.popup.startPolling();
      if (completion === "stop") {
        this.popup.stop();
      } else {
        pretender.get("/session/current.json", () => response({}));
        await this.clock.tickAsync(3010);
      }
      await this.clock.tickAsync(1000);
      assert.strictEqual(
        this.success.callCount,
        completion === "success" ? 1 : 0,
        "only success is reported"
      );
      assert.true(this.window.close.calledOnce, "the popup is closed");
      assert.strictEqual(this.clock.countTimers(), 0, "all timers are cleared");
    });
  }

  test("late preparation cannot navigate a replacement window", async function (assert) {
    let finish;
    this.popup.open("about:blank");
    this.popup.navigate(
      "/old",
      () => new Promise((resolve) => (finish = resolve))
    );
    await this.clock.tickAsync(0);
    this.popup.stop();
    this.popup.open("about:blank");
    finish();
    await this.clock.tickAsync(0);
    assert.true(this.window.location.replace.notCalled);
  });

  test("closing during preparation never navigates or starts polling", async function (assert) {
    this.popup.open("about:blank");
    this.window.closed = true;
    this.popup.navigate("/login", () => Promise.resolve());
    await this.clock.tickAsync(0);
    assert.true(this.window.location.replace.notCalled);
    assert.strictEqual(this.clock.countTimers(), 0);
  });
  test("COOP callback rechecks a suspended attempt without a focus edge", async function (assert) {
    document.hasFocus.returns(true);
    this.start(true);
    this.window.closed = true;
    await this.clock.tickAsync(3010);
    const requests = pretender.handledRequests.length;
    await this.clock.tickAsync(3000);
    assert.strictEqual(pretender.handledRequests.length, requests);
    this.channel.onmessage();
    await this.clock.tickAsync(10);
    assert.true(
      this.success.notCalled,
      "a notification alone is not authentication"
    );
    pretender.get("/session/current.json", () => response({}));
    this.channel.onmessage();
    await this.clock.tickAsync(10);
    assert.true(this.success.calledOnce);
    assert.true(this.channel.close.calledOnce);
  });

  test("callback arriving during a pending session request gets another check", async function (assert) {
    pretender.get("/session/current.json", () => response(404, {}), 1000);
    this.start(true);
    await this.clock.tickAsync(3001);
    this.channel.onmessage();
    pretender.get("/session/current.json", () => response({}));
    await this.clock.tickAsync(1010);
    assert.true(this.success.calledOnce);
  });

  test("unavailable notification channel retains bounded polling for COOP", async function (assert) {
    this.broadcast.throws(new Error("unavailable"));
    document.hasFocus.returns(true);
    this.start(true);
    this.window.closed = true;
    await this.clock.tickAsync(3010);
    pretender.get("/session/current.json", () => response({}));
    await this.clock.tickAsync(3010);
    assert.true(this.success.calledOnce);
  });

  test("authenticated callback notifies same-origin parents and self-closes", function (assert) {
    sessionStorage.setItem("discourse:embed:popup-callback", "1");
    const close = sinon.stub(window, "close");
    callbackInitializer.initialize({ lookup: () => ({ id: 1 }) });
    assert.true(this.broadcast.calledWith(AUTH_POPUP_CHANNEL));
    assert.true(this.channel.postMessage.calledOnceWith("complete"));
    assert.true(this.channel.close.calledOnce);
    assert.true(close.calledOnce);
    assert.strictEqual(
      sessionStorage.getItem("discourse:embed:popup-callback"),
      null
    );
  });
  test("callback parameter works when session storage is unavailable", function (assert) {
    const originalURL = window.location.href;
    const url = new URL(originalURL);
    url.searchParams.set("embed_signin_callback", "1");
    window.history.replaceState(null, "", url);
    sinon.stub(Storage.prototype, "setItem").throws(new Error("unavailable"));
    const close = sinon.stub(window, "close");
    try {
      callbackInitializer.initialize({ lookup: () => ({ id: 1 }) });
      assert.true(this.channel.postMessage.calledOnceWith("complete"));
      assert.true(close.calledOnce);
    } finally {
      window.history.replaceState(null, "", originalURL);
    }
  });
});
