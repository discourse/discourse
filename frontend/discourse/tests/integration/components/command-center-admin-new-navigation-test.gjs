import { render } from "@ember/test-helpers";
import { module, test } from "qunit";
import PreloadStore from "discourse/lib/preload-store";
import CommandCenter from "discourse/static/command-center/components/command-center";
import { resetAdminProviderCache } from "discourse/static/command-center/providers/admin-provider";
import adminSearchFixtures from "discourse/tests/fixtures/admin-search-fixtures";
import { tabSettings } from "discourse/tests/helpers/admin-ia-helpers";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import {
  logIn,
  updateCurrentUser,
} from "discourse/tests/helpers/qunit-helpers";

module(
  "Integration | Component | CommandCenter | admin new navigation",
  function (hooks) {
    setupRenderingTest(hooks);

    hooks.beforeEach(function () {
      pretender.get("/admin/features/registry.json", () =>
        response({
          adminFeatures: { features: [], tabs: [], redirects: [] },
          adminTabSettings: tabSettings(),
        })
      );
      pretender.get("/admin/search/all.json", () =>
        response(adminSearchFixtures["/admin/search/all.json"])
      );
      pretender.get("/admin/config/site_settings.json", () =>
        response({ site_settings: [] })
      );
      pretender.get("/u/search/users", () =>
        response({ users: [], groups: [] })
      );
      PreloadStore.remove("adminFeatures");
      PreloadStore.remove("adminTabSettings");
      resetAdminProviderCache();
      logIn(this.owner);
      updateCurrentUser({ id: 1, admin: true, moderator: false });
    });

    hooks.afterEach(function () {
      PreloadStore.remove("adminFeatures");
      PreloadStore.remove("adminTabSettings");
      resetAdminProviderCache();
    });

    test("on: lists the features once their index loads while open", async function (assert) {
      this.siteSettings.admin_new_navigation = true;

      await render(
        <template><CommandCenter @initialQuery="error logs" /></template>
      );

      assert
        .dom(
          '[data-command-id="admin:feature:developers/developer/error-logs"]'
        )
        .exists("the feature tab, without typing again");
      assert
        .dom('[data-command-id="admin:page:admin_logs_error_logs"]')
        .doesNotExist("not today's page the tab opens");
    });

    test("on: lists the tab, not today's page it shows in place", async function (assert) {
      this.siteSettings.admin_new_navigation = true;

      await render(
        <template><CommandCenter @initialQuery="backups" /></template>
      );

      assert
        .dom('[data-command-id="admin:feature:advanced/backups/backups"]')
        .exists();
      assert.dom('[data-command-id="admin:page:admin_backups"]').doesNotExist();
    });

    test("off: lists today's pages", async function (assert) {
      this.siteSettings.admin_new_navigation = false;

      await render(
        <template><CommandCenter @initialQuery="backups" /></template>
      );

      assert.dom('[data-command-id="admin:page:admin_backups"]').exists();
      assert
        .dom('[data-command-id="admin:feature:advanced/backups"]')
        .doesNotExist();
    });
  }
);
