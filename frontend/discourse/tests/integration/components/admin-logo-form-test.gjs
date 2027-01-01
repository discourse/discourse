import { click, fillIn, render } from "@ember/test-helpers";
import { module, test } from "qunit";
import sinon from "sinon";
import AdminLogoForm from "discourse/admin/components/admin-logo-form";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";

module("Integration | Component | AdminLogoForm", function (hooks) {
  setupRenderingTest(hooks);

  // parity: logo.screenshots.save
  test("saves the app screenshots as one list", async function (assert) {
    const refresh = sinon.stub(
      this.owner.lookup("service:site-setting-change-tracker"),
      "refreshPage"
    );
    this.siteSettings.manifest_screenshots = "/one.png";
    pretender.get("/admin/config/site_settings.json", () =>
      response({ site_settings: [] })
    );
    pretender.put("/admin/config/logo.json", ({ requestBody }) => {
      assert.step(new URLSearchParams(requestBody).get("manifest_screenshots"));
      return response({});
    });

    await render(<template><AdminLogoForm /></template>);
    await click(".admin-logo-form__mobile-section .collapsable");
    await fillIn(".simple-list .add-value-input", "/two.png");
    await click(".simple-list .add-value-btn");
    await click(".admin-logo-form button[type=submit]");

    assert.verifySteps(["/one.png|/two.png"]);
    assert.true(refresh.calledOnce, "the page shows the new images");
  });
});
