import { tracked } from "@glimmer/tracking";
import { getOwner } from "@ember/owner";
import { click, render, select, settled, waitUntil } from "@ember/test-helpers";
import { module, test } from "qunit";
import sinon from "sinon";
import WebhookEvents from "discourse/admin/components/webhook-events";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, {
  parsePostData,
  response,
} from "discourse/tests/helpers/create-pretender";
import { publishToMessageBus } from "discourse/tests/helpers/qunit-helpers";
import dSelect from "discourse/tests/helpers/ui-kit/select/d-select-helper";
import { i18n } from "discourse-i18n";

const PING = ".webhook-events__ping-button";
const REDELIVER =
  ".web-hook-events-actions .btn-default:not(.webhook-events__ping-button)";

function webhookEvent(id, status) {
  return {
    id,
    status,
    web_hook_id: 3,
    duration: 1000,
    created_at: "2026-01-02T03:04:05Z",
    headers: "{}",
    payload: "{}",
    response_headers: "{}",
    response_body: "",
  };
}

module("Integration | Component | WebhookEvents", function (hooks) {
  setupRenderingTest(hooks);

  hooks.beforeEach(function () {
    this.events = [webhookEvent(1, 200), webhookEvent(2, 500)];
    pretender.get("/admin/api/web_hook_events/3", () =>
      response({ web_hook_events: this.events })
    );
    this.dialog = getOwner(this).lookup("service:dialog");
    this.renderEvents = () =>
      render(
        <template>
          <WebhookEvents @status={{this.status}} @webhookId={{3}} />
        </template>
      );
  });

  // parity: webhooks.events.empty
  test("says when there are no events", async function (assert) {
    this.events = [];
    await this.renderEvents();

    assert
      .dom(".web-hook-events-listing")
      .includesText(i18n("admin.web_hooks.events.none"));
    assert.dom(REDELIVER).isDisabled();
  });

  test("a slower answer to an earlier status doesn't replace the latest one's", async function (assert) {
    const answers = {};
    pretender.get(
      "/admin/api/web_hook_events/3",
      ({ queryParams }) =>
        new Promise((resolve) => {
          const id = queryParams.status === "failed" ? 2 : 1;
          answers[queryParams.status] = () =>
            resolve(response({ web_hook_events: [webhookEvent(id, 200)] }));
        })
    );
    const status = tracked("successful");

    render(
      <template>
        <WebhookEvents @status={{status.value}} @webhookId={{3}} />
      </template>
    );
    await waitUntil(() => answers.successful);
    status.value = "failed";
    await waitUntil(() => answers.failed);
    answers.failed();
    answers.successful();
    await settled();

    assert.dom(".event-id").exists({ count: 2 }, "the heading and one event");
    assert.dom(".web-hook-events li .event-id").hasText("2");
  });

  // parity: webhooks.events.ping
  test("a ping can be sent again once its event arrives", async function (assert) {
    pretender.post("/admin/api/web_hooks/3/ping", () => response({}));
    await this.renderEvents();

    await click(PING);
    assert.dom(PING).isDisabled();

    await publishToMessageBus("/web_hook_events/3", {
      event_type: "ping",
      web_hook_event_id: 9,
    });
    assert.dom(PING).isEnabled();
  });

  // parity: webhooks.events.incoming
  test("new events are counted, and listed first on a click", async function (assert) {
    pretender.get("/admin/api/web_hooks/3/events/bulk", ({ queryParams }) => {
      assert.deepEqual(queryParams.ids, ["9"]);
      return response([webhookEvent(9, 200)]);
    });
    await this.renderEvents();

    await publishToMessageBus("/web_hook_events/3", { web_hook_event_id: 9 });
    await publishToMessageBus("/web_hook_events/3", { web_hook_event_id: 9 });
    assert
      .dom(".alert-info")
      .hasText(i18n("admin.web_hooks.events.incoming", { count: 1 }));
    assert.dom(".web-hook-events li").exists({ count: 2 });

    await click(".alert-info");
    assert.dom(".alert-info").doesNotExist();
    assert.dom(".web-hook-events li").exists({ count: 3 });
    assert.dom(".web-hook-events li:first-child .event-id").hasText("9");
  });

  // parity: webhooks.events.redeliver-failed.confirm
  test("redelivers only the failed events, after a confirmation", async function (assert) {
    const confirm = sinon.stub(this.dialog, "yesNoConfirm");
    pretender.post(
      "/admin/api/web_hooks/3/events/failed_redeliver",
      ({ requestBody }) => {
        assert.step(parsePostData(requestBody)["event_ids[]"].join());
        return response({ event_ids: [2] });
      }
    );
    await this.renderEvents();

    await click(REDELIVER);
    assert.strictEqual(
      confirm.firstCall.args[0].message,
      i18n("admin.web_hooks.events.redeliver_failed_confirm", { count: 1 })
    );
    assert.verifySteps([]);

    await confirm.firstCall.args[0].didConfirm();
    await settled();
    assert.verifySteps(["2"]);
    assert.dom(REDELIVER).isDisabled();

    await publishToMessageBus("/web_hook_events/3", {
      type: "redelivered",
      web_hook_event: { ...webhookEvent(2, 200), response_body: "fine" },
    });
    assert
      .dom(".web-hook-events li:nth-child(2) .status")
      .hasText("200", "the row shows the result when it arrives");
  });

  // parity: webhooks.events.redeliver-failed.none
  test("says when nothing was left to redeliver", async function (assert) {
    const confirm = sinon.stub(this.dialog, "yesNoConfirm");
    const alert = sinon.stub(this.dialog, "alert");
    pretender.post("/admin/api/web_hooks/3/events/failed_redeliver", () =>
      response({ event_ids: [] })
    );
    await this.renderEvents();

    await click(REDELIVER);
    await confirm.firstCall.args[0].didConfirm();
    assert.true(
      alert.calledWith(i18n("admin.web_hooks.events.no_events_to_redeliver"))
    );
  });

  test("filters the events by status, with the new select controls", async function (assert) {
    this.siteSettings.enable_new_select_controls = true;
    const menu = ".delivery-status-filters.d-select";
    const status = tracked(undefined);
    const requested = [];
    pretender.get("/admin/api/web_hook_events/7", (request) => {
      requested.push(request.queryParams.status);
      return response({ web_hook_events: [], total_rows_web_hook_events: 0 });
    });

    await render(
      <template>
        <WebhookEvents @status={{status.value}} @webhookId={{7}} />
      </template>
    );

    assert
      .dSelect(menu)
      .hasLabel(i18n("admin.web_hooks.events.filter_status.all"));
    assert
      .dom(menu)
      .hasAria("label", i18n("admin.web_hooks.events.filter_by_status"));

    await dSelect(menu).select("failed");

    await dSelect(menu).selectNone();

    assert.deepEqual(requested, [undefined, "failed", undefined]);
  });

  test("filters by status in the new navigation, until the filter is reset", async function (assert) {
    this.siteSettings.admin_new_navigation = true;
    const status = tracked(undefined);
    pretender.get("/admin/api/web_hook_events/3", ({ queryParams }) => {
      assert.step(queryParams.status ?? "all");
      return response({ web_hook_events: this.events });
    });

    await render(
      <template>
        <WebhookEvents @status={{status.value}} @webhookId={{3}} />
      </template>
    );
    await select(".d-filter-controls__dropdown", "failed");
    await click(".d-filter-controls__reset");

    assert.dom(".d-filter-controls__dropdown").hasValue("all");
    assert.verifySteps(["all", "failed", "all"]);
    assert.dom(".web-hook-events-actions").doesNotExist();
    assert.dom(".webhook-events__redeliver-button").isEnabled();
    assert.dom(PING).exists();
  });
});
