import { click, fillIn, render } from "@ember/test-helpers";
import { module, test } from "qunit";
import AdminEmailAdvancedTest from "discourse/admin/components/admin-email-advanced-test";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";

module("Integration | Component | AdminEmailAdvancedTest", function (hooks) {
  setupRenderingTest(hooks);

  test("shows an error and no result when parsing fails", async function (assert) {
    pretender.post("/admin/email/advanced-test", () =>
      response(422, { errors: ["unparseable"] })
    );

    this.owner.lookup("service:dialog").alert = () => assert.step("error");

    await render(<template><AdminEmailAdvancedTest /></template>);
    await fillIn("textarea.email-body", "not an email");
    await click(".email-advanced-test button");

    assert.dom(".text").doesNotExist();
    assert.verifySteps(["error"]);
  });
});
