import { click, render } from "@ember/test-helpers";
import { module, test } from "qunit";
import AdminFeatureWhatsNew from "discourse/admin/components/admin-feature-whats-new";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";

module("Integration | Component | AdminFeatureWhatsNew", function (hooks) {
  setupRenderingTest(hooks);

  // parity: whats-new.check-for-updates
  test("lists new features and checks for updates", async function (assert) {
    pretender.get("/admin/whats-new.json", ({ queryParams }) => {
      assert.step(`force_refresh=${queryParams.force_refresh}`);
      return response({
        new_features: [
          {
            id: 1,
            title: "New color palettes",
            description: "Accessible palettes.",
            created_at: "2021-01-18T19:59:29.666Z",
          },
        ],
      });
    });

    this.currentUser.set("has_unseen_features", true);

    await render(<template><AdminFeatureWhatsNew /></template>);
    assert.dom(".admin-new-feature-item").exists({ count: 1 });
    assert.false(this.currentUser.has_unseen_features, "marks them seen");

    await click(".d-page-subheader .btn-primary");
    assert.verifySteps(["force_refresh=false", "force_refresh=true"]);
  });

  test("leads with the installed version, which Updates owns", async function (assert) {
    pretender.get("/admin/version_check.json", () =>
      response({
        installed_version: "3.6.0",
        latest_version: "3.7.0",
        missing_versions_count: 1,
        updated_at: "2026-12-18T10:00:00Z",
      })
    );

    await render(<template><AdminFeatureWhatsNew /></template>);

    assert
      .dom(".admin-feature-whats-new__version .db-system__value")
      .hasText("3.6.0");
    assert
      .dom(".admin-feature-whats-new__version .db-system__footer.--warning")
      .exists();
  });
});
