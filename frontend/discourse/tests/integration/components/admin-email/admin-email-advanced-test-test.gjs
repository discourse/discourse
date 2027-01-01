import { click, fillIn, render } from "@ember/test-helpers";
import { module, test } from "qunit";
import AdminEmailAdvancedTest from "discourse/admin/components/admin-email-advanced-test";
import EmailAdvancedTestState from "discourse/admin/lib/email-advanced-test-state";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";

module("Integration | Component | AdminEmailAdvancedTest", function (hooks) {
  setupRenderingTest(hooks);

  test("parses the pasted email into its state", async function (assert) {
    pretender.post("/admin/email/advanced-test", () =>
      response({ format: 1, text: "Hello", elided: "Bye" })
    );
    const state = new EmailAdvancedTestState();

    await render(
      <template><AdminEmailAdvancedTest @state={{state}} /></template>
    );
    await fillIn("textarea.email-body", "Hello\n\nBye");
    await click(".email-advanced-test button");

    assert.dom(".text pre").hasText("Hello");
    assert.dom(".elided pre").hasText("Bye");
    assert.strictEqual(state.email, "Hello\n\nBye");
  });
});
