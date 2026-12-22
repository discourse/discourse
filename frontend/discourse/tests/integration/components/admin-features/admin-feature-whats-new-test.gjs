import { click, render } from "@ember/test-helpers";
import { module, test } from "qunit";
import AdminFeatureWhatsNew from "discourse/admin/components/admin-feature-whats-new";
import ModalContainer from "discourse/components/modal-container";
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

  test("lists features the same way with or without a screenshot", async function (assert) {
    pretender.get("/admin/whats-new.json", () =>
      response({
        new_features: [
          {
            id: 1,
            emoji: "🎨",
            title: "New color palettes",
            description: "Accessible **palettes**.",
            link: "https://meta.discourse.org/t/1",
            screenshot_url: "/images/avatar.png",
            // the 1st in UTC, still the 31st west of it
            released_at: "2021-02-01T00:00:00.000Z",
          },
          {
            id: 2,
            emoji: "🐢",
            title: "Slow mode",
            description: "Slower.",
            released_at: "2021-01-18T00:00:00.000Z",
          },
        ],
      })
    );

    await render(
      <template><AdminFeatureWhatsNew /><ModalContainer /></template>
    );

    assert
      .dom("[data-new-features-group='February 2021'] #new-color-palettes")
      .exists("groups by the month it was released in, in UTC");
    assert
      .dom("#new-color-palettes .admin-new-feature-details__date")
      .hasText("Feb 1, 2021");
    assert.dom("#new-color-palettes h3").hasText("🎨 New color palettes");
    assert.dom("#slow-mode h3").hasText("🐢 Slow mode");
    assert.dom("#slow-mode button").doesNotExist();
    assert.dom("#slow-mode .admin-new-feature-item__learn-more").doesNotExist();

    await click("#new-color-palettes .admin-new-feature-item__screenshot");

    assert
      .dom(".admin-new-feature-modal .d-modal__title-text")
      .hasText("New color palettes");
    assert
      .dom(".admin-new-feature-modal__screenshot")
      .hasAttribute("src", "/images/avatar.png");
    assert
      .dom(".admin-new-feature-modal .admin-new-feature-details__description")
      .hasText("Accessible palettes.");
    assert
      .dom(".admin-new-feature-modal .admin-new-feature-item__learn-more")
      .hasAttribute("href", "https://meta.discourse.org/t/1");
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
