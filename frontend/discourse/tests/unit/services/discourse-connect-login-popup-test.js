import { setupTest } from "ember-qunit";
import { module, test } from "qunit";
import sinon from "sinon";
import { deferAnonymousAction } from "discourse/lib/anonymous-action";
import cookie, { removeCookie } from "discourse/lib/cookie";
import EmbedMode from "discourse/lib/embed-mode";
import pretender, { response } from "discourse/tests/helpers/create-pretender";

module("Unit | Service | discourse-connect-login-popup", function (hooks) {
  setupTest(hooks);

  hooks.beforeEach(function () {
    this.clock = sinon.useFakeTimers();
    this.activation = sinon
      .stub(navigator.userActivation, "isActive")
      .get(() => true);
    this.settings = this.owner.lookup("service:site-settings");
    this.settings.enable_discourse_connect = true;
    this.settings.discourse_connect_login_popup = true;
    this.settings.auth_immediately = true;
    this.settings.login_required = false;
    this.originalEmbed = EmbedMode.enabled;
    EmbedMode.enabled = false;
    removeCookie("destination_url");
    this.service = this.owner.lookup("service:discourse-connect-login-popup");
    this.window = {
      closed: false,
      close: sinon.stub(),
      focus: sinon.stub(),
      location: { replace: sinon.stub() },
    };
    this.open = sinon.stub(window, "open").returns(this.window);
    this.reload = sinon.stub(this.service, "_reload");
  });

  hooks.afterEach(function () {
    this.service.destroy();
    removeCookie("destination_url");
    EmbedMode.enabled = this.originalEmbed;
    sinon.restore();
  });

  test("default auth_immediately allows explicit login with a local callback", function (assert) {
    assert.true(this.service.start());
    assert.strictEqual(this.open.firstCall.args[0], "about:blank");
    assert.true(this.open.firstCall.args[2].includes("popup=yes"));
    const url = new URL(
      this.window.location.replace.firstCall.args[0],
      window.location.origin
    );
    assert.strictEqual(url.pathname, "/session/sso");
    assert.strictEqual(
      url.searchParams.get("return_path"),
      "/?embed_signin_callback=1"
    );
  });

  test("timeout releases polling and listeners without closing the provider", async function (assert) {
    const channel = { close: sinon.stub() };
    sinon.stub(window, "BroadcastChannel").returns(channel);
    const removeFocus = sinon.spy(window, "removeEventListener");
    const removeVisibility = sinon.spy(document, "removeEventListener");
    pretender.get("/session/current.json", () => response(404, {}));

    this.service.start();
    await this.clock.tickAsync(299_500);
    this.window.closed = true;
    window.dispatchEvent(new Event("focus"));
    this.window.closed = false;
    await this.clock.tickAsync(510);

    assert.true(this.window.close.notCalled, "the provider is not closed");
    assert.true(channel.close.calledOnce, "the notification channel is closed");
    assert.true(
      removeFocus.calledWith("focus"),
      "the focus listener is removed"
    );
    assert.true(
      removeVisibility.calledWith("visibilitychange"),
      "the visibility listener is removed"
    );
    assert.strictEqual(this.clock.countTimers(), 0, "all timers are cleared");

    const requests = pretender.handledRequests.length;
    window.dispatchEvent(new Event("focus"));
    document.dispatchEvent(new Event("visibilitychange"));
    channel.onmessage();
    await this.clock.tickAsync(6000);
    assert.strictEqual(
      pretender.handledRequests.length,
      requests,
      "no further session checks run"
    );
    assert.true(this.reload.notCalled, "timeout does not reload the page");
  });

  test("setting off and non-client sites keep redirects", function (assert) {
    this.settings.discourse_connect_login_popup = false;
    assert.false(this.service.start());
    this.settings.discourse_connect_login_popup = true;
    this.settings.enable_discourse_connect = false;
    assert.false(this.service.start());
    assert.true(this.open.notCalled);
  });

  test("embedded, forced-login, webview, read-only and special destinations are excluded", function (assert) {
    EmbedMode.enabled = true;
    assert.false(this.service.start());
    EmbedMode.enabled = false;
    this.settings.login_required = true;
    assert.false(this.service.start());
    this.settings.login_required = false;
    const capabilities = this.owner.lookup("service:capabilities");
    sinon.stub(capabilities, "isAppWebview").get(() => true);
    assert.false(this.service.start());
    sinon.restore();
    const site = this.owner.lookup("service:site");
    sinon.stub(site, "isReadOnly").get(() => true);
    assert.false(this.service.start());
    sinon.restore();
    cookie("destination_url", "/invites/example");
    assert.false(this.service.start());
  });

  test("programmatic login without user activation keeps the redirect", function (assert) {
    this.activation.get(() => false);
    assert.false(this.service.start());
    assert.true(this.open.notCalled);
  });

  test("blocked popup leaves normal login available", function (assert) {
    this.open.returns(null);
    assert.false(this.service.start());
  });

  test("anonymous action opens before saving and navigates only after saving", async function (assert) {
    pretender.post(
      "/anonymous-action",
      () => {
        assert.true(this.open.calledOnce, "window opened synchronously");
        assert.true(
          this.window.location.replace.notCalled,
          "not navigated before save"
        );
        return response({});
      },
      1000
    );
    deferAnonymousAction(this.service, "like_post", { post_id: 123 });
    assert.true(this.open.calledOnce, "no async boundary before opening");
    await this.clock.tickAsync(500);
    assert.true(this.window.location.replace.notCalled);
    await this.clock.tickAsync(1000);
    assert.true(this.window.location.replace.calledOnce);
  });

  test("failed intent save still navigates, repeated clicks do not overwrite intent", async function (assert) {
    const save = sinon.stub().returns(response(500, {}));
    pretender.post("/anonymous-action", save);
    deferAnonymousAction(this.service, "like_post", { post_id: 123 });
    deferAnonymousAction(this.service, "like_post", { post_id: 456 });
    await this.clock.tickAsync(10);
    assert.true(save.calledOnce);
    assert.true(this.open.calledOnce);
    assert.true(this.window.location.replace.calledOnce);
  });

  test("blocked deferred login saves intent before the original redirect", async function (assert) {
    this.open.returns(null);
    const transition = {};
    const redirect = sinon
      .stub(this.owner.lookup("service:router"), "transitionTo")
      .returns(transition);
    pretender.post("/anonymous-action", () => response({}), 1000);
    deferAnonymousAction(this.service, "like_post", { post_id: 123 });
    assert.true(redirect.notCalled);
    await this.clock.tickAsync(1010);
    assert.true(redirect.calledOnceWith("login"));
    assert.true(transition.wantsTo);
  });
});
