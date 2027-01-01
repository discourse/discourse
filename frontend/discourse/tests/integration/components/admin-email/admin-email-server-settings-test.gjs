import { click, fillIn, render } from "@ember/test-helpers";
import { module, test } from "qunit";
import AdminEmailServerSettings from "discourse/admin/components/admin-email-server-settings";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";

module("Integration | Component | AdminEmailServerSettings", function (hooks) {
  setupRenderingTest(hooks);

  test("shows the server settings and sends a test email", async function (assert) {
    const settings = [{ name: "address", value: "smtp.example.com" }];
    pretender.post("/admin/email/test", (request) => {
      assert.step(request.requestBody);
      return response({ sent_test_email_message: "Sent" });
    });

    await render(
      <template>
        <AdminEmailServerSettings
          @deliveryMethod="smtp"
          @settings={{settings}}
        />
      </template>
    );
    assert.dom(".table tr:first-child td").hasText("smtp");
    assert.dom(".table").includesText("smtp.example.com");
    assert.dom(".btn-primary").isDisabled();

    await fillIn(".admin-controls input", "test@example.com");
    await click(".btn-primary");

    assert.verifySteps(["email_address=test%40example.com"]);
    assert.dom(".result-message").hasText("Sent");
  });
});
