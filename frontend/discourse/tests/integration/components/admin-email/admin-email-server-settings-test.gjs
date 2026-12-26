import { click, fillIn, render } from "@ember/test-helpers";
import { module, test } from "qunit";
import AdminEmailServerSettings from "discourse/admin/components/admin-email-server-settings";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";

module("Integration | Component | AdminEmailServerSettings", function (hooks) {
  setupRenderingTest(hooks);

  test("shows the server settings and sends a test email", async function (assert) {
    pretender.get("/admin/email/server-settings.json", () =>
      response({
        delivery_method: "smtp",
        settings: [{ name: "address", value: "smtp.example.com" }],
      })
    );
    pretender.post("/admin/email/test", () =>
      response({ sent_test_email_message: "Sent" })
    );

    await render(<template><AdminEmailServerSettings /></template>);
    assert.dom(".table").includesText("smtp.example.com");
    assert.dom(".btn-primary").isDisabled();

    await fillIn(
      ".admin-email-server-settings__test input",
      "test@example.com"
    );
    await click(".btn-primary");
    assert.dom(".admin-email-server-settings__result").hasText("Sent");
  });
});
