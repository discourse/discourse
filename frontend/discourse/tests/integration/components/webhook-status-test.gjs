import { getOwner } from "@ember/owner";
import { render, rerender } from "@ember/test-helpers";
import { module, test } from "qunit";
import WebhookStatus from "discourse/admin/components/webhook-status";
import CoreFabricators from "discourse/lib/fabricators";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";

module("Integration | Component | WebhookStatus", function (hooks) {
  setupRenderingTest(hooks);

  const DELIVERY_STATUSES = [
    { id: 1, name: "inactive" },
    { id: 2, name: "failed" },
    { id: 3, name: "successful" },
    { id: 4, name: "disabled" },
  ];

  // parity: webhooks.list.status
  test("deliveryStatus", async function (assert) {
    const webhook = new CoreFabricators(getOwner(this)).webhook();
    await render(
      <template>
        <WebhookStatus
          @deliveryStatuses={{DELIVERY_STATUSES}}
          @webhook={{webhook}}
        />
      </template>
    );

    assert.dom().hasText("Inactive");

    webhook.set("last_delivery_status", 2);

    await rerender();

    assert.dom().hasText("Failed");
  });

  // parity: webhooks.list.status
  test("statusLabelClass", async function (assert) {
    const webhook = new CoreFabricators(getOwner(this)).webhook();
    await render(
      <template>
        <WebhookStatus
          @deliveryStatuses={{DELIVERY_STATUSES}}
          @webhook={{webhook}}
        />
      </template>
    );

    assert.dom(".status-label").hasClass("--inactive");

    webhook.set("last_delivery_status", 2);
    await rerender();
    assert.dom(".status-label").hasClass("--critical");

    webhook.set("last_delivery_status", 3);
    await rerender();
    assert.dom(".status-label").hasClass("--success");

    webhook.set("last_delivery_status", 4);
    await rerender();
    assert.dom(".status-label").hasClass("--inactive");
  });
});
