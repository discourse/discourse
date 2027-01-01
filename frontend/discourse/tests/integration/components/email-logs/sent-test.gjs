import { render } from "@ember/test-helpers";
import { module, test } from "qunit";
import EmailLogsSent from "discourse/admin/components/email-logs/sent";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";

module("Integration | Component | EmailLogsSent", function (hooks) {
  setupRenderingTest(hooks);

  test("lists the sent emails", async function (assert) {
    pretender.get("/admin/email-logs/sent.json", () =>
      response([{ id: 7, to_address: "a@example.com", email_type: "digest" }])
    );

    await render(<template><EmailLogsSent /></template>);

    assert
      .dom("[data-test-email-log-row-id='7'] .sent-email-address")
      .hasText("a@example.com");
  });
});
