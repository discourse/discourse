import { visit } from "@ember/test-helpers";
import { test } from "qunit";
import {
  registerUniversalDeprecationHandler,
  unregisterUniversalDeprecationHandler,
} from "discourse/lib/deprecated";
import { withPluginApi } from "discourse/lib/plugin-api";
import {
  restoreCountingDeprecation,
  skipCountingDeprecation,
} from "discourse/tests/helpers/deprecation-counter";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";
import {
  disableRaiseOnDeprecation,
  enableRaiseOnDeprecation,
} from "discourse/tests/helpers/raise-on-deprecation";

const DEPRECATION_ID = "discourse.plugin-outlet.deprecated.downloader";

for (const [navigation, admin_new_navigation, url] of [
  ["today's admin", false, "/admin/backups/logs"],
  ["new navigation", true, "/admin/features/advanced/backups/backups"],
]) {
  acceptance(
    `Admin - Removed downloader outlet, ${navigation}`,
    function (needs) {
      const ids = [];
      const handler = (message, options) => ids.push(options?.id);

      needs.user({ admin: true });
      needs.settings({ admin_new_navigation, enable_backups: true });
      needs.pretender((server, helper) => {
        server.get("/admin/backups/status.json", () =>
          helper.response({
            is_operation_running: false,
            can_rollback: false,
            allow_restore: false,
          })
        );
        server.get("/admin/backups.json", () => helper.response([]));
        server.get("/admin/features/registry.json", () =>
          helper.response({
            adminFeatures: { redirects: [] },
            adminTabSettings: {},
          })
        );
      });
      needs.hooks.beforeEach(() => {
        ids.length = 0;
        disableRaiseOnDeprecation();
        skipCountingDeprecation(DEPRECATION_ID);
        registerUniversalDeprecationHandler(handler);
      });
      needs.hooks.afterEach(() => {
        unregisterUniversalDeprecationHandler(handler);
        restoreCountingDeprecation(DEPRECATION_ID);
        enableRaiseOnDeprecation();
      });

      test("warns when a connector renders into it", async function (assert) {
        withPluginApi((api) =>
          api.renderInOutlet(
            "downloader",
            <template>
              <span class="outlet-marker">Downloader</span>
            </template>
          )
        );
        await visit(url);

        assert.dom(".outlet-marker").hasText("Downloader");
        assert.true(ids.includes(DEPRECATION_ID));
      });

      test("doesn't warn without one", async function (assert) {
        await visit(url);
        assert.false(ids.includes(DEPRECATION_ID));
      });
    }
  );
}
