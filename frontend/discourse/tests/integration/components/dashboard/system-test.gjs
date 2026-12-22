import { render } from "@ember/test-helpers";
import { module, test } from "qunit";
import DashboardSystem from "discourse/admin/components/dashboard/system";
import { withPluginApi } from "discourse/lib/plugin-api";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import { i18n } from "discourse-i18n";

module("Integration | Component | Dashboard | System", function (hooks) {
  setupRenderingTest(hooks, { stubRouter: true });

  // parity: dashboard.system.storage.manage-backups
  test("uses local storage for capacity and renders a full disk bar", async function (assert) {
    const data = {
      version: {
        installed_version: "3.6.0",
        missing_versions_count: 0,
      },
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
      .hasAttribute("href", "/admin/backups", "Manage backups opens Backups");
  });

  // parity: dashboard.system.version
  test("shows the installed version, extra commits and a GitHub link", async function (assert) {
    const data = {
      version: {
        installed_version: "3.6.0.beta3",
        installed_sha: "abcdef0123456789",
        installed_describe: "v3.6.0.beta3 +12",
        missing_versions_count: 0,
        updated_at: "2026-12-18T10:00:00Z",
      },
    };

    await render(<template><DashboardSystem @data={{data}} /></template>);

    assert.dom(".db-system__value").hasText("3.6.0.beta3");
    assert
      .dom(".db-pill")
      .hasText(i18n("admin.dashboard.sections.system.commits", { count: 12 }));
    assert
      .dom("a.db-system__link")
      .hasAttribute(
        "href",
        "https://github.com/discourse/discourse/commits/abcdef0123456789"
      );
    assert
      .dom(".db-system__footer.--ok")
      .hasText(i18n("admin.dashboard.up_to_date"));
  });

  // parity: dashboard.system.version.update-available
  test("warns when an update is available", async function (assert) {
    const data = {
      version: {
        installed_version: "3.5.0",
        latest_version: "3.6.0",
        missing_versions_count: 2,
        updated_at: "2026-12-18T10:00:00Z",
      },
    };

    await render(<template><DashboardSystem @data={{data}} /></template>);

    assert.dom(".db-system__footer.--warning").hasText(
      i18n("admin.dashboard.sections.system.update_available", {
        version: "3.6.0",
      })
    );
  });

  // parity: dashboard.system.version.check-pending
  test("says when the update check hasn't run yet", async function (assert) {
    const data = {
      version: {
        installed_version: "3.6.0",
        updated_at: "2026-12-18T10:00:00Z",
        stale_data: true,
        version_check_pending: true,
      },
    };

    await render(<template><DashboardSystem @data={{data}} /></template>);

    assert
      .dom(".db-system__footer.--ok")
      .hasText(i18n("admin.dashboard.version_check_pending"));
  });

  // parity: dashboard.system.version.check-failed
  test("flags a failed update check", async function (assert) {
    const data = {
      version: { installed_version: "3.6.0", updated_at: null },
    };

    await render(<template><DashboardSystem @data={{data}} /></template>);

    assert
      .dom(".db-system__footer.--critical")
      .hasText(i18n("admin.dashboard.sections.system.update_check_failed"));
  });

  // parity: dashboard.system.whats-new-link
  test("links to What's new next to the last update", async function (assert) {
    const data = {
      version: { installed_version: "3.6.0", updated_at: null },
      discourse_updated_at: "2026-12-01T10:00:00Z",
    };

    await render(<template><DashboardSystem @data={{data}} /></template>);

    assert
      .dom(".db-system__block.--status .db-system__label")
      .hasText(i18n("admin.dashboard.sections.system.discourse_updated"));
    assert
      .dom(".db-system__block.--status .db-system__link")
      .hasText(i18n("admin.dashboard.whats_new_in_discourse"));
  });

  test("links to Updates for the version while the new navigation is on", async function (assert) {
    this.siteSettings.admin_new_navigation = true;
    const data = {
      version: {
        installed_version: "3.6.0",
        latest_version: "3.7.0",
        missing_versions_count: 1,
        updated_at: "2026-12-18T10:00:00Z",
      },
      discourse_updated_at: "2026-12-01T10:00:00Z",
    };

    await render(<template><DashboardSystem @data={{data}} /></template>);

    assert
      .dom(".db-system__block.--version .db-system__link")
      .hasText(i18n("admin.dashboard.sections.system.version_in_updates"))
      .hasAttribute("href", /^\/admin\/features\/[^/]+\/updates$/);
    assert.dom(".db-system__value").doesNotExist("no version shown");
    assert.dom(".db-system__footer.--warning").doesNotExist("no update state");
    assert.dom(".db-system__block.--status").doesNotExist("no last update");
  });

  // parity: extension-points.outlet.admin-upgrade-header
  test("passes the version check to the admin-upgrade-header outlet", async function (assert) {
    withPluginApi((api) =>
      api.renderInOutlet(
        "admin-upgrade-header",
        <template>
          <span class="test-upgrade-banner">
            {{@outletArgs.versionCheck.latest_version}}
          </span>
        </template>
      )
    );
    const data = {
      version: {
        installed_version: "3.5.0",
        latest_version: "3.6.0",
        missing_versions_count: 1,
        updated_at: "2026-12-18T10:00:00Z",
      },
    };

    await render(<template><DashboardSystem @data={{data}} /></template>);

    assert.dom(".db-system__block .test-upgrade-banner").hasText("3.6.0");
  });
});
