import { click, fillIn, render } from "@ember/test-helpers";
import { module, test } from "qunit";
import AdminRecentChanges from "discourse/admin/components/admin-recent-changes";
import { resetAdminFeatures } from "discourse/admin/lib/admin-ia-plugin-features";
import { addAdminFeature } from "discourse/tests/helpers/admin-ia-helpers";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import { i18n } from "discourse-i18n";

const change = (id, subject, previous_value, new_value) => ({
  id,
  subject,
  previous_value,
  new_value,
  acting_user: { username: "sam" },
  created_at: "2026-12-16T10:00:00Z",
});

const rowIds = () =>
  [...document.querySelectorAll("[data-change-id]")].map((row) =>
    Number(row.dataset.changeId)
  );

module("Integration | Component | AdminRecentChanges", function (hooks) {
  setupRenderingTest(hooks);

  hooks.beforeEach(function () {
    addAdminFeature({
      section: "appearance",
      item: { id: "gadgets", name: "Gadgets" },
      tabs: [{ id: "looks", name: "Looks", settings: ["shiny_title"] }],
    });
    pretender.get("/admin/config/site_settings.json", () =>
      response({
        site_settings: [
          { setting: "shiny_title", humanized_name: "Shiny title" },
          { setting: "contact_email", humanized_name: "Contact email" },
          { setting: "github_secret", humanized_name: "Github secret" },
          { setting: "selectable_avatars", humanized_name: "Avatars" },
          { setting: "enable_badges", humanized_name: "Enable badges" },
        ],
      })
    );
  });

  hooks.afterEach(() => resetAdminFeatures());

  test("names each setting with its place and reverts one to its previous value", async function (assert) {
    let reverted;
    pretender.get("/admin/logs/staff_action_logs.json", ({ queryParams }) => {
      assert.step(queryParams.action_name);
      return response({
        staff_action_logs: [change(7, "shiny_title", "Old", "New")],
      });
    });
    pretender.put("/admin/site_settings/shiny_title", ({ requestBody }) => {
      reverted = new URLSearchParams(requestBody).get("shiny_title");
      return response({});
    });

    await render(<template><AdminRecentChanges /></template>);

    assert.verifySteps(["change_site_setting"]);
    assert
      .dom("[data-change-id='7'] .--overview")
      .hasAttribute("title", "shiny_title")
      .includesText("Shiny title");
    assert
      .dom("[data-change-id='7'] .admin-recent-changes__place")
      .hasText("Gadgets");
    assert.dom("[data-change-id='7'] del").hasText("Old");
    assert.dom("[data-change-id='7'] ins").hasText("New");
    assert.dom("[data-change-id='7']").includesText("sam");

    await click("[data-change-id='7'] .admin-recent-changes__revert");

    assert.strictEqual(reverted, "Old");
    assert.verifySteps(["change_site_setting"], "reloads the changes");
  });

  test("filters by setting name, key or place", async function (assert) {
    pretender.get("/admin/logs/staff_action_logs.json", () =>
      response({
        staff_action_logs: [
          change(1, "shiny_title", "a", "b"),
          change(2, "contact_email", "a@b.c", "d@e.f"),
        ],
      })
    );

    await render(<template><AdminRecentChanges /></template>);
    assert.deepEqual(rowIds(), [1, 2]);

    await fillIn(".d-filter-controls__input", "contact e");
    assert.deepEqual(rowIds(), [2], "by name");

    await fillIn(".d-filter-controls__input", "CONTACT_");
    assert.deepEqual(rowIds(), [2], "by key");

    await fillIn(".d-filter-controls__input", "gadg");
    assert.deepEqual(rowIds(), [1], "by place");

    await fillIn(".d-filter-controls__input", "nothing");
    assert
      .dom(".admin-recent-changes__empty")
      .hasText(i18n("admin.new_navigation.recent_changes.empty"));
  });

  test("offers no revert that couldn't restore the value", async function (assert) {
    pretender.get("/admin/logs/staff_action_logs.json", () =>
      response({
        staff_action_logs: [
          change(3, "github_secret", "[FILTERED]", "[FILTERED]"),
          change(5, "selectable_avatars", "[#<Upload id: 1, url: …>]", ""),
          change(9, "removed_setting", "true", "false"),
        ],
      })
    );

    await render(<template><AdminRecentChanges /></template>);

    assert.dom("[data-change-id='3']").exists();
    assert
      .dom("[data-change-id='3'] .admin-recent-changes__revert")
      .doesNotExist();
    assert
      .dom("[data-change-id='5'] .admin-recent-changes__revert")
      .doesNotExist("older logs of image lists can't be written back");
    assert
      .dom("[data-change-id='9'] .admin-recent-changes__revert")
      .doesNotExist("a removed setting can't be changed");
  });

  test("keeps the key when setting names can't load", async function (assert) {
    pretender.get("/admin/logs/staff_action_logs.json", () =>
      response({ staff_action_logs: [change(4, "title", "a", "b")] })
    );
    pretender.get("/admin/config/site_settings.json", () => response(500, {}));

    await render(<template><AdminRecentChanges /></template>);

    assert.dom("[data-change-id='4'] .--overview").includesText("title");
  });

  test("says so when there are no changes", async function (assert) {
    await render(<template><AdminRecentChanges /></template>);

    assert
      .dom(".admin-recent-changes__empty")
      .hasText(i18n("admin.new_navigation.recent_changes.empty"));
  });

  test("reverting a feature's setting moves its switch too", async function (assert) {
    const toggles = this.owner.lookup("service:admin-feature-toggles");
    toggles.values = { enable_badges: false };
    pretender.get("/admin/logs/staff_action_logs.json", () =>
      response({
        staff_action_logs: [change(7, "enable_badges", "true", "false")],
      })
    );
    pretender.put("/admin/site_settings/enable_badges", () => response({}));

    await render(<template><AdminRecentChanges /></template>);
    await click("[data-change-id='7'] .admin-recent-changes__revert");

    assert.true(toggles.isOn("enable_badges"));
  });
});
