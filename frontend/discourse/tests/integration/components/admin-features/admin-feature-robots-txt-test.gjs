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

  test("says whether the site's robots.txt is overridden", async function (assert) {
    pretender.get("/admin/customize/robots", () =>
      response({ robots_txt: "User-agent: *", overridden: true })
    );
    const changed = (overridden) => assert.step(`${overridden}`);

    await render(
      <template>
        <AdminFeatureRobotsTxt @onOverriddenChange={{changed}} />
      </template>
    );

    assert.verifySteps(["true"]);
    assert
      .dom(".robots-txt-edit h3")
      .doesNotExist("its section heading is the title");
  });
});
