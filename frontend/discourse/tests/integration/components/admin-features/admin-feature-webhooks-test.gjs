import { render } from "@ember/test-helpers";
import { module, test } from "qunit";
import AdminFeatureWebhooks from "discourse/admin/components/admin-feature-webhooks";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";

module("Integration | Component | AdminFeatureWebhooks", function (hooks) {
  setupRenderingTest(hooks);

  test("lists today's webhooks", async function (assert) {
    pretender.get("/admin/api/web_hooks", () =>
      response({
        web_hooks: [
          {
            id: 1,
            payload_url: "https://example.com/hook",
            last_delivery_status: 1,
          },
        ],
        extras: { delivery_statuses: [{ id: 1, name: "inactive" }] },
      })
    );

    await render(<template><AdminFeatureWebhooks /></template>);
    assert.dom(".admin-web_hooks__items").includesText("example.com");
  });
});
