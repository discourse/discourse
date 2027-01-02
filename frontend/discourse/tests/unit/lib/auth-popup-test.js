import { setupTest } from "ember-qunit";
import { module, test } from "qunit";
import sinon from "sinon";
import callbackInitializer from "discourse/instance-initializers/embed-signin-popup-callback";
import AuthPopup, { AUTH_POPUP_CHANNEL } from "discourse/lib/auth-popup";
import pretender, { response } from "discourse/tests/helpers/create-pretender";

const SESSION = "/session/current.json";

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
    this.start = () => {
      this.popup.open("/login", {
        onSuccess: this.success,
        cancelOnReturn: true,
      });
      this.popup.startPolling();
    };
    this.check = sinon.stub().returns(response(404, {}));
    pretender.get(SESSION, this.check);
  });

  hooks.afterEach(function () {
    this.popup.stop();
    sinon.restore();
  });

  test("isolates the opener and focuses the existing popup on repeat clicks", function (assert) {
    this.popup.open("/login");
    this.popup.open("/login");
    assert.strictEqual(this.window.opener, null);
    assert.true(this.open.calledOnce);
    assert.true(this.window.focus.calledOnce);
  });

  test("the default embed flow closes a timed-out popup", function (assert) {
    const onTimeout = sinon.stub();
    this.popup.open("/login", { onTimeout });
    this.clock.tick(5 * 60 * 1000);
    assert.true(onTimeout.calledOnce);
    assert.true(this.window.close.calledOnce);
  });

  test("returning to the parent pauses polling but a later focus can confirm login", async function (assert) {
    this.start();
    this.window.closed = true;
    window.dispatchEvent(new Event("focus"));
    await this.clock.tickAsync(10_000);
    assert.true(this.check.calledOnce, "only the final session check ran");
    this.check.returns(response({ current_user: { id: 1 } }));
    window.dispatchEvent(new Event("focus"));
    await this.clock.tickAsync(2000);
    assert.true(this.success.calledOnce);
  });

  test("a detached popup can notify an already-focused parent but cannot authenticate it", async function (assert) {
    document.hasFocus.returns(true);
    this.start();
    this.window.closed = true;
    await this.clock.tickAsync(10_000);
    assert.true(this.check.calledOnce, "regular polling stopped");
    this.channel.onmessage();
    await this.clock.tickAsync(10);
    assert.true(
      this.success.notCalled,
      "the server still reports an anonymous session"
    );
    this.check.returns(response({ current_user: { id: 1 } }));
    this.channel.onmessage();
    await this.clock.tickAsync(10);
    assert.true(this.success.calledOnce, "verified without a focus change");
  });

  test("without a notification channel, polling survives a severed window handle", async function (assert) {
    this.broadcast.throws(new Error("unavailable"));
    document.hasFocus.returns(true);
    this.start();
    this.window.closed = true;
    await this.clock.tickAsync(4000);
    this.check.returns(response({ current_user: { id: 1 } }));
    await this.clock.tickAsync(4000);
    assert.true(this.success.calledOnce);
  });

  test("a notification during a pending session check prompts an immediate recheck", async function (assert) {
    pretender.get(SESSION, this.check, true);
    this.start();
    await this.clock.tickAsync(4000);
    this.channel.onmessage();
    pretender.get(SESSION, () => response({ current_user: { id: 1 } }));
    pretender.resolve(this.check.firstCall.args[0]);
    await this.clock.tickAsync(10);
    assert.true(this.success.calledOnce, "does not wait for the next poll");
  });

  test("late preparation cannot navigate a replacement window", async function (assert) {
    const { promise, resolve } = Promise.withResolvers();
    this.popup.open("about:blank");
    this.popup.navigate("/old", () => promise);
    await this.clock.tickAsync(0);
    this.popup.stop();
    this.popup.open("about:blank");
    resolve();
    await this.clock.tickAsync(0);
    assert.true(this.window.location.replace.notCalled);
  });

  test("closing during preparation cancels navigation and polling", async function (assert) {
    this.popup.open("about:blank");
    this.popup.navigate("/login", () => Promise.resolve());
    this.window.closed = true;
    await this.clock.tickAsync(4000);
    assert.true(this.window.location.replace.notCalled);
    assert.true(this.check.notCalled);
  });

  test("an authenticated callback notifies the parent and clears the pending sign-in", function (assert) {
    const key = "discourse:embed:popup-callback";
    sessionStorage.setItem(key, "1");
    const close = sinon.stub(window, "close");
    callbackInitializer.initialize({ lookup: () => ({ id: 1 }) });
    assert.true(this.broadcast.calledWith(AUTH_POPUP_CHANNEL));
    assert.true(this.channel.postMessage.calledOnceWith("complete"));
    assert.true(close.calledOnce);
    assert.strictEqual(sessionStorage.getItem(key), null);
  });

  test("the callback parameter works without session storage", function (assert) {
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
