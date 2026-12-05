import { tracked } from "@glimmer/tracking";
import { click, render } from "@ember/test-helpers";
import { module, test } from "qunit";
import WebhookEvents from "discourse/admin/components/webhook-events";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import dSelect from "discourse/tests/helpers/d-select-helper";
import { i18n } from "discourse-i18n";

module("Integration | Component | WebhookEvents", function (hooks) {
  setupRenderingTest(hooks);

  test("filters the events by status, with the new select controls", async function (assert) {
    this.siteSettings.enable_new_select_controls = true;
    const select = ".delivery-status-filters.d-select";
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
      .dSelect(select)
      .hasLabel(i18n("admin.web_hooks.events.filter_status.all"));
    assert
      .dom(select)
      .hasAria("label", i18n("admin.web_hooks.events.filter_by_status"));

    await dSelect(select).select("failed");
    assert.dSelect(select).hasValue("failed");

    await dSelect(select).open();
    await click("[role='option'].--none");
    assert
      .dSelect(select)
      .hasLabel(i18n("admin.web_hooks.events.filter_status.all"));

    assert.deepEqual(requested, [undefined, "failed", undefined]);
  });
});
