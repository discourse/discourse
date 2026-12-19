import { click, render } from "@ember/test-helpers";
import { module, test } from "qunit";
import EmailLogsRejected from "discourse/admin/components/email-logs/rejected";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";

module("Integration | Component | EmailLogsRejected", function (hooks) {
  setupRenderingTest(hooks);

  test("opens the incoming email from a row", async function (assert) {
    pretender.get("/admin/email-logs/rejected.json", () =>
      response([{ id: 7, from_address: "a@example.com", error: "Bounced" }])
    );
    pretender.get("/admin/email-logs/incoming/7.json", () =>
      response({ id: 7 })
    );
    this.owner.lookup("service:modal").show = (_, { model }) =>
      assert.step(`incoming ${model.id}`);

    await render(<template><EmailLogsRejected /></template>);
    await click(".incoming-email-link");

    assert.verifySteps(["incoming 7"]);
  });
});
