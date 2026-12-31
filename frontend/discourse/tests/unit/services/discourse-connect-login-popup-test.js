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
    this.navigate = sinon.stub();
    this.close = sinon.stub();
    this.open = sinon.stub(window, "open").returns({
      close: this.close,
      location: { replace: this.navigate },
    });
    this.reload = sinon.stub(this.service, "_reload");
  });

  hooks.afterEach(function () {
    this.service.destroy();
    removeCookie("destination_url");
    EmbedMode.enabled = this.originalEmbed;
    sinon.restore();
  });

  test("explicit login uses a local callback and reloads only after session verification", async function (assert) {
    pretender.get("/session/current.json", () => response(404, {}));
    assert.true(
      this.service.start(),
      "handles explicit login even with auth_immediately"
    );
    const url = new URL(
      this.navigate.firstCall.args[0],
      window.location.origin
    );
    assert.strictEqual(url.pathname, "/session/sso");
    assert.strictEqual(
      url.searchParams.get("return_path"),
      "/?embed_signin_callback=1"
    );

    await this.clock.tickAsync(4000);
    assert.true(this.reload.notCalled, "anonymous session");
    pretender.get("/session/current.json", () =>
      response({ current_user: { id: 1 } })
    );
    await this.clock.tickAsync(4000);
    assert.true(this.close.calledOnce, "closes the popup");
    assert.true(this.reload.calledOnce, "reloads the parent");
  });

  test("timeout leaves the provider open and ignores late authentication", async function (assert) {
    const check = sinon.stub().returns(response({ current_user: { id: 1 } }));
    pretender.get("/session/current.json", check, true);
    this.service.start();
    await this.clock.tickAsync(5 * 60 * 1000);
    pretender.resolve(check.firstCall.args[0]);
    await this.clock.tickAsync(4000);
    assert.true(check.calledOnce, "polling has stopped");
    assert.true(this.close.notCalled, "the user can finish at the provider");
    assert.true(
      this.reload.notCalled,
      "the expired attempt cannot reload the parent"
    );
  });

  test("requires both settings and an explicit user gesture", function (assert) {
    this.settings.discourse_connect_login_popup = false;
    assert.false(this.service.start(), "popup disabled");
    this.settings.discourse_connect_login_popup = true;
    this.settings.enable_discourse_connect = false;
    assert.false(this.service.start(), "DiscourseConnect disabled");
    this.settings.enable_discourse_connect = true;
    this.activation.get(() => false);
    assert.false(this.service.start(), "programmatic login");
    assert.true(this.open.notCalled);
  });

  test("preserves existing login flows for excluded contexts", function (assert) {
    const capabilities = this.owner.lookup("service:capabilities");
    const site = this.owner.lookup("service:site");
    assert.true(this.service.isEligible, "ordinary anonymous visit");
    EmbedMode.enabled = true;
    assert.false(this.service.isEligible, "embedded");
    EmbedMode.enabled = false;
    this.settings.login_required = true;
    assert.false(this.service.isEligible, "forced login");
    this.settings.login_required = false;
    const webview = sinon.stub(capabilities, "isAppWebview").get(() => true);
    assert.false(this.service.isEligible, "app webview");
    webview.restore();
    const readOnly = sinon.stub(site, "isReadOnly").get(() => true);
    assert.false(this.service.isEligible, "read only");
    readOnly.restore();
    cookie("destination_url", "/invites/example");
    assert.false(this.service.isEligible, "existing destination");
  });

  test("blocked explicit login falls back to the caller", function (assert) {
    this.open.returns(null);
    assert.false(this.service.start());
  });

  test("opens synchronously but waits for the anonymous action before navigating", async function (assert) {
    const save = sinon.stub().returns(response({}));
    pretender.post("/anonymous-action", save, true);
    deferAnonymousAction(this.service, "like_post", { post_id: 123 });
    assert.true(
      this.open.calledOnceWith("about:blank"),
      "still in the click handler"
    );
    await this.clock.tickAsync(0);
    assert.true(this.navigate.notCalled, "save still pending");
    pretender.resolve(save.firstCall.args[0]);
    await this.clock.tickAsync(10);
    assert.true(this.navigate.calledOnce, "continues after saving");
  });

  test("a failed save does not block login or let a second click overwrite the action", async function (assert) {
    const save = sinon.stub().returns(response(500, {}));
    pretender.post("/anonymous-action", save);
    deferAnonymousAction(this.service, "like_post", { post_id: 123 });
    deferAnonymousAction(this.service, "like_post", { post_id: 456 });
    await this.clock.tickAsync(10);
    assert.true(save.calledOnce);
    assert.true(this.open.calledOnce);
    assert.true(this.navigate.calledOnce);
  });

  test("blocked deferred login saves the action before redirecting", async function (assert) {
    this.open.returns(null);
    const transition = {};
    const redirect = sinon
      .stub(this.owner.lookup("service:router"), "transitionTo")
      .returns(transition);
    const save = sinon.stub().returns(response({}));
    pretender.post("/anonymous-action", save, true);
    deferAnonymousAction(this.service, "like_post", { post_id: 123 });
    await this.clock.tickAsync(0);
    assert.true(redirect.notCalled, "save still pending");
    pretender.resolve(save.firstCall.args[0]);
    await this.clock.tickAsync(10);
    assert.true(redirect.calledOnceWith("login"));
    assert.true(transition.wantsTo);
  });
});
