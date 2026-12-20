import { fillIn, triggerKeyEvent, visit } from "@ember/test-helpers";
import { test } from "qunit";
import {
  acceptance,
  metaModifier,
} from "discourse/tests/helpers/qunit-helpers";

acceptance("Command Center - Admin, new navigation on", function (needs) {
  needs.user({ admin: true });
  needs.settings({ enable_command_center: true, admin_new_navigation: true });
  needs.pretender((server, helper) => {
    server.get("/admin/features/registry.json", () =>
      helper.response({
        adminFeatures: { features: [], tabs: [], redirects: [] },
        adminTabSettings: {},
      })
    );
    server.get("/admin/config/site_settings.json", () =>
      helper.response({ site_settings: [] })
    );
    server.get("/u/search/users", () =>
      helper.response({ users: [], groups: [] })
    );
    server.get("/search/query", () =>
      helper.response({ topics: [], posts: [], users: [], categories: [] })
    );
  });

  test("finds feature pages, History and settings in All settings", async function (assert) {
    await visit("/latest");
    await triggerKeyEvent(document, "keydown", "K", metaModifier);

    await fillIn(".command-center__input", "backups");
    assert
      .dom('[data-command-id="admin:feature:advanced/backups"]')
      .hasAttribute("href", "/admin/features/advanced/backups");

    await fillIn(".command-center__input", "error logs");
    assert
      .dom('[data-command-id="admin:feature:developers/developer/error-logs"]')
      .hasAttribute("href", "/logs");
    assert
      .dom('[data-command-id="admin:page:admin_logs_error_logs"]')
      .doesNotExist();

    await fillIn(".command-center__input", "history");
    assert
      .dom('[data-command-id="admin:feature:history"]')
      .hasAttribute("href", "/admin/history");

    await fillIn(".command-center__input", "title");
    assert
      .dom('[data-command-id="admin:setting:title"]')
      .hasAttribute("href", "/admin/all-settings?filter=title");
    assert
      .dom('[data-command-id="admin-all-settings:title"]')
      .hasAttribute("href", "/admin/all-settings?filter=title");
  });
});
