import { render, waitFor } from "@ember/test-helpers";
import { module, test } from "qunit";
import AdminFeatureMcp from "discourse/admin/components/admin-feature-mcp";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";

module("Integration | Component | AdminFeatureMcp", function (hooks) {
  setupRenderingTest(hooks);

  test("shows today's OAuth clients in the OAuth clients tab", async function (assert) {
    pretender.get("/admin/mcp/clients.json", () =>
      response({
        clients: [
          {
            id: 7,
            client_id: "example-client",
            name: "Example client",
            registration_type: "pre_registered",
            trust_state: "approved",
            blocked: false,
            authorization_count: 1,
          },
        ],
        meta: {},
      })
    );

    await render(<template><AdminFeatureMcp @tab="oauth-clients" /></template>);
    await waitFor(".admin-mcp__table");

    assert
      .dom(".admin-mcp__table tbody tr")
      .exists({ count: 1 })
      .includesText("Example client");
  });

  test("shows today's overview, with the setup checklist, in the Overview tab", async function (assert) {
    pretender.get("/admin/mcp/overview.json", () =>
      response({
        endpoint: "https://example.com/mcp",
        catalog: {},
        metrics: { approved_oauth_clients: 2 },
        setup_checklist: [{ label: "Enable server", complete: false }],
        warnings: [],
      })
    );

    await render(<template><AdminFeatureMcp @tab="overview" /></template>);
    await waitFor(".admin-mcp__endpoint");

    assert.dom(".admin-mcp__endpoint code").hasText("https://example.com/mcp");
    assert.dom(".admin-mcp__usage").includesText("2");
    assert.dom(".admin-mcp__setup").includesText("Enable server");
  });
});
