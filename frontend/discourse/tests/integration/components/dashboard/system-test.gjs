import { render } from "@ember/test-helpers";
import { module, test } from "qunit";
import DashboardSystem from "discourse/admin/components/dashboard/system";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import { i18n } from "discourse-i18n";

module("Integration | Component | Dashboard | System", function (hooks) {
  setupRenderingTest(hooks, { stubRouter: true });

  test("uses local storage for capacity and renders a full disk bar", async function (assert) {
    const data = {
      storage: {
        backups: {
          count: 1,
          remote: true,
          used_bytes: 1024,
        },
        uploads: {
          free_bytes: 0,
          remote: false,
          used_bytes: 2048,
        },
      },
    };

    await render(<template><DashboardSystem @data={{data}} /></template>);

    assert
      .dom(".db-system__block.--storage .db-system__value")
      .hasText(
        "2 KB used",
        "excludes remote storage from the local disk total"
      );
    assert
      .dom(".db-system__block.--storage .db-bar-track")
      .exists("renders a capacity bar when no local space remains");
    assert
      .dom(".db-system__block.--storage .db-bar-fill")
      .hasAttribute("style", /width:\s*100(?:\.0)?%/, "fills the storage bar");
    assert
      .dom(".db-system__block.--storage .db-system__link")
      .hasAttribute(
        "href",
        "/admin/features/backups/overview",
        "Backups' Overview has the details"
      );
  });

  // parity: dashboard.system.whats-new-link
  test("leaves the version and What's new to Updates, linking there", async function (assert) {
    const data = { storage: null };

    await render(<template><DashboardSystem @data={{data}} /></template>);

    assert.dom(".db-system__value").doesNotExist();
    assert
      .dom(".db-system__block.--version .db-system__link")
      .hasAttribute("href", "/admin/features/updates/what-s-new")
      .hasText(i18n("admin.dashboard.sections.system.version_in_updates"));
  });
});
