import { setupTest } from "ember-qunit";
import { module, test } from "qunit";
import sinon from "sinon";
import EmailPreviewState from "discourse/admin/lib/email-preview-state";
import EmailPreview from "discourse/admin/models/email-preview";

module("Unit | Lib | email-preview-state", function (hooks) {
  setupTest(hooks);

  hooks.beforeEach(function () {
    this.state = new EmailPreviewState(this.owner);
    this.state.username = "eviltrout";
    this.state.email = "preview@example.com";
  });

  hooks.afterEach(function () {
    sinon.restore();
  });

  test("an older refresh that finishes last is discarded", async function (assert) {
    const older = Promise.withResolvers();
    sinon
      .stub(EmailPreview, "findPreview")
      .onFirstCall()
      .returns(older.promise)
      .onSecondCall()
      .resolves(EmailPreview.create({ subject: "Newest preview" }));

    const first = this.state.refresh();
    this.state.updateLocale("fr");
    await this.state.refresh();
    older.resolve(EmailPreview.create({ subject: "Older preview" }));
    await first;

    assert.strictEqual(this.state.model.subject, "Newest preview");
    assert.false(this.state.previewStale);
  });

  test("a send that finishes after the selection changed is ignored", async function (assert) {
    sinon.stub(EmailPreview, "findPreview").resolves(EmailPreview.create());
    await this.state.refresh();
    const sent = Promise.withResolvers();
    sinon.stub(EmailPreview, "sendPreview").returns(sent.promise);

    const sending = this.state.sendEmail();
    this.state.updateLocale("en");
    sent.resolve({ success: "OK" });
    await sending;

    assert.false(this.state.sentEmail);
  });

  test("a send that fails after cancelPending shows no error", async function (assert) {
    sinon.stub(EmailPreview, "findPreview").resolves(EmailPreview.create());
    await this.state.refresh();
    const sent = Promise.withResolvers();
    sinon.stub(EmailPreview, "sendPreview").returns(sent.promise);
    const alert = sinon.stub(this.owner.lookup("service:dialog"), "alert");

    const sending = this.state.sendEmail();
    this.state.cancelPending();
    sent.resolve({ errors: ["Stale error"] });
    await sending;

    assert.true(alert.notCalled);
  });

  test("each refresh reports its choices", async function (assert) {
    sinon.stub(EmailPreview, "findPreview").resolves(EmailPreview.create());
    const state = new EmailPreviewState(this.owner, {
      onRefresh: (params) => assert.step(`${params.username} ${params.locale}`),
    });
    state.username = "sam";
    state.updateLocale("fr");

    await state.refresh();

    assert.verifySteps(["sam fr"]);
  });
});
