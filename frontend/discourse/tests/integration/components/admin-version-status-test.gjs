import { render } from "@ember/test-helpers";
import { module, test } from "qunit";
import AdminVersionStatus from "discourse/admin/components/admin-version-status";
import { withPluginApi } from "discourse/lib/plugin-api";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import { i18n } from "discourse-i18n";

module("Integration | Component | AdminVersionStatus", function (hooks) {
  setupRenderingTest(hooks);

  // parity: dashboard.system.version
  test("shows the installed version, extra commits and a GitHub link", async function (assert) {
    const version = {
      installed_version: "3.6.0.beta3",
      installed_sha: "abcdef0123456789",
      installed_describe: "v3.6.0.beta3 +12",
      missing_versions_count: 0,
      updated_at: "2026-12-18T10:00:00Z",
    };

    await render(
      <template><AdminVersionStatus @version={{version}} /></template>
    );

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
    const version = {
      installed_version: "3.5.0",
      latest_version: "3.6.0",
      missing_versions_count: 2,
      updated_at: "2026-12-18T10:00:00Z",
    };

    await render(
      <template><AdminVersionStatus @version={{version}} /></template>
    );

    assert.dom(".db-system__footer.--warning").hasText(
      i18n("admin.dashboard.sections.system.update_available", {
        version: "3.6.0",
      })
    );
  });

  // parity: dashboard.system.version.check-pending
  test("says when the update check hasn't run yet", async function (assert) {
    const version = {
      installed_version: "3.6.0",
      updated_at: "2026-12-18T10:00:00Z",
      stale_data: true,
      version_check_pending: true,
    };

    await render(
      <template><AdminVersionStatus @version={{version}} /></template>
    );

    assert
      .dom(".db-system__footer.--ok")
      .hasText(i18n("admin.dashboard.version_check_pending"));
  });

  // parity: dashboard.system.version.check-failed
  test("flags a failed update check", async function (assert) {
    const version = { installed_version: "3.6.0", updated_at: null };

    await render(
      <template><AdminVersionStatus @version={{version}} /></template>
    );

    assert
      .dom(".db-system__footer.--critical")
      .hasText(i18n("admin.dashboard.sections.system.update_check_failed"));
  });

  test("says when Discourse was last updated", async function (assert) {
    const version = {
      installed_version: "3.6.0",
      updated_at: null,
      discourse_updated_at: "2026-12-01T10:00:00Z",
    };

    await render(
      <template><AdminVersionStatus @version={{version}} /></template>
    );

    assert
      .dom(".admin-version-status__updated")
      .includesText(i18n("admin.dashboard.sections.system.discourse_updated"));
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
    const version = {
      installed_version: "3.5.0",
      latest_version: "3.6.0",
      missing_versions_count: 1,
      updated_at: "2026-12-18T10:00:00Z",
    };

    await render(
      <template><AdminVersionStatus @version={{version}} /></template>
    );

    assert.dom(".admin-version-status .test-upgrade-banner").hasText("3.6.0");
  });
});
