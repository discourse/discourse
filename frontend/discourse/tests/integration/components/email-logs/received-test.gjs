import { render } from "@ember/test-helpers";
import { module, test } from "qunit";
import EmailLogsReceived from "discourse/admin/components/email-logs/received";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";

module("Integration | Component | EmailLogsReceived", function (hooks) {
  setupRenderingTest(hooks);

  test("links a row's subject to its post", async function (assert) {
    pretender.get("/admin/email-logs/received.json", () =>
      response([
        {
          id: 7,
          from_address: "a@example.com",
          subject: "Hello",
          post_url: "/t/hello/1/1",
        },
      ])
    );

    await render(<template><EmailLogsReceived /></template>);

    assert
      .dom("[data-test-email-log-row-id='7'] a[href='/t/hello/1/1']")
      .hasText("Hello");
  });
});
