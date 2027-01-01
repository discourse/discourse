import { getOwner } from "@ember/owner";
import { click, render, settled } from "@ember/test-helpers";
import { module, test } from "qunit";
import sinon from "sinon";
import WebhookEvent from "discourse/admin/components/webhook-event";
import RestModel from "discourse/models/rest";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";

module("Integration | Component | WebhookEvent", function (hooks) {
  setupRenderingTest(hooks);

  hooks.beforeEach(function () {
    this.event = RestModel.create({
      id: 7,
      web_hook_id: 3,
      status: 500,
      duration: 1230,
      created_at: "2026-01-02T03:04:05Z",
      request_url: "https://example.com/hook",
      headers: '{"X-Discourse-Event":"ping"}',
      payload: '{"ping":"OK"}',
      response_headers: '{"Server":"test"}',
      response_body: "Something broke",
    });
  });

  // parity: webhooks.events.details
  test("shows the request and the response, one at a time", async function (assert) {
    await render(<template><WebhookEvent @event={{this.event}} /></template>);

    assert.dom(".details").doesNotExist();

    await click(".actions .btn:nth-child(1)");
    assert.dom(".details").includesText("https://example.com/hook");
    assert.dom(".details").includesText("X-Discourse-Event: ping");
    assert.dom(".details").includesText('"ping": "OK"');

    await click(".actions .btn:nth-child(2)");
    assert.dom(".details").includesText("Server: test");
    assert.dom(".details").includesText("Something broke");
    assert.dom(".details").doesNotIncludeText("https://example.com/hook");

    await click(".actions .btn:nth-child(2)");
    assert.dom(".details").doesNotExist();
  });

  // parity: webhooks.events.redeliver.confirm
  test("redelivers after a confirmation and shows the new status", async function (assert) {
    const confirm = sinon.stub(
      getOwner(this).lookup("service:dialog"),
      "yesNoConfirm"
    );
    pretender.post("/admin/api/web_hooks/3/events/7/redeliver", () => {
      assert.step("redelivered");
      return response({ web_hook_event: { id: 7, status: 200 } });
    });

    await render(<template><WebhookEvent @event={{this.event}} /></template>);
    assert.dom(".status .text-danger").hasText("500");

    await click(".actions .btn:nth-child(3)");
    assert.verifySteps([], "waits for the confirmation");

    await confirm.firstCall.args[0].didConfirm();
    assert.verifySteps(["redelivered"]);
    await settled();
    assert.dom(".status").hasText("200");
  });
});
