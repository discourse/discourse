import { render } from "@ember/test-helpers";
import { module, test } from "qunit";
import AdminFeatureRobotsTxt from "discourse/admin/components/admin-feature-robots-txt";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";

module("Integration | Component | AdminFeatureRobotsTxt", function (hooks) {
  setupRenderingTest(hooks);

  test("loads today's robots.txt into the editor", async function (assert) {
    pretender.get("/admin/customize/robots", () =>
      response({ robots_txt: "User-agent: *", overridden: true })
    );

    await render(<template><AdminFeatureRobotsTxt /></template>);

    assert.dom(".robots-txt-input").hasValue("User-agent: *");
    assert.dom(".overridden").exists();
  });
});
