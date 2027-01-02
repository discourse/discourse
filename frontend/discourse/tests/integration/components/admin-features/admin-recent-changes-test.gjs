import { click, fillIn, findAll, render } from "@ember/test-helpers";
import { module, test } from "qunit";
import AdminRecentChanges from "discourse/admin/components/admin-recent-changes";
import { stubSiteSettings } from "discourse/tests/helpers/admin-ia-helpers";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import { i18n } from "discourse-i18n";

const change = {
  id: 7,
  subject: "title",
  previous_value: "Old",
  new_value: "New",
  acting_user: { username: "sam" },
  created_at: "2026-12-16T10:00:00Z",
};

module("Integration | Component | AdminRecentChanges", function (hooks) {
  setupRenderingTest(hooks);

  hooks.beforeEach(function () {
    stubSiteSettings([{ setting: "title", humanized_name: "Title" }]);
  });

  test("lists setting changes and reverts one to its previous value", async function (assert) {
    let reverted;
    pretender.get("/admin/logs/staff_action_logs.json", ({ queryParams }) => {
      assert.strictEqual(queryParams.action_name, "change_site_setting");
      return response({ staff_action_logs: [change] });
    });
    pretender.put("/admin/site_settings/title", ({ requestBody }) => {
      reverted = new URLSearchParams(requestBody).get("title");
      return response({});
    });

    await render(<template><AdminRecentChanges /></template>);

    assert
      .dom("[data-change-id='7'] .--overview")
      .hasAttribute("title", "title");
    assert.dom("[data-change-id='7'] .--overview").includesText("Title");
    assert.dom("[data-change-id='7'] del").hasText("Old");
    assert.dom("[data-change-id='7'] ins").hasText("New");

    await click("[data-change-id='7'] .admin-recent-changes__revert");

    assert.strictEqual(reverted, "Old");
  });

  test("filters by a setting's name or key", async function (assert) {
    stubSiteSettings([
      { setting: "title", humanized_name: "Title" },
      { setting: "min_post_length", humanized_name: "Minimum post length" },
    ]);
    pretender.get("/admin/logs/staff_action_logs.json", () =>
      response({
        staff_action_logs: [
          change,
          { ...change, id: 8, subject: "min_post_length" },
        ],
      })
    );
    const shownFor = async (term) => {
      await fillIn(".d-filter-controls__input", term);
      return findAll("[data-change-id]").map((row) => row.dataset.changeId);
    };

    await render(<template><AdminRecentChanges /></template>);

    assert.deepEqual(await shownFor("minimum p"), ["8"], "by name");
    assert.deepEqual(await shownFor("MIN_POST"), ["8"], "by key");
    assert.deepEqual(await shownFor("nothing"), []);
    assert.dom(".admin-recent-changes__empty").exists();
    assert.deepEqual(await shownFor(""), ["7", "8"]);
  });

  test("offers no revert that couldn't restore the value", async function (assert) {
    pretender.get("/admin/logs/staff_action_logs.json", () =>
      response({
        staff_action_logs: [
          { ...change, previous_value: "[FILTERED]", new_value: "[FILTERED]" },
          { ...change, id: 8, previous_value: "[#<Upload id: 1>]" },
          { ...change, id: 9, subject: "removed_setting" },
        ],
      })
    );

    await render(<template><AdminRecentChanges /></template>);

    assert.dom("[data-change-id='7']").exists();
    assert
      .dom("[data-change-id='7'] .admin-recent-changes__revert")
      .doesNotExist();
    assert
      .dom("[data-change-id='8'] .admin-recent-changes__revert")
      .doesNotExist("older logs of image lists can't be written back");
    assert
      .dom("[data-change-id='9'] .admin-recent-changes__revert")
      .doesNotExist("a removed setting can't be changed");
  });

  test("says so when there are no changes", async function (assert) {
    pretender.get("/admin/logs/staff_action_logs.json", () =>
      response({ staff_action_logs: [] })
    );

    await render(<template><AdminRecentChanges /></template>);

    assert.dom(".admin-recent-changes__table").doesNotExist();
    assert
      .dom(".admin-recent-changes__empty")
      .includesText(i18n("admin.new_navigation.recent_changes.empty"));
  });

  test("reverting a feature's setting moves its switch too", async function (assert) {
    const toggles = this.owner.lookup("service:admin-feature-toggles");
    toggles.values = { enable_badges: false };
    stubSiteSettings([
      { setting: "enable_badges", humanized_name: "Enable badges" },
    ]);
    pretender.get("/admin/features/setup.json", ({ queryParams }) => {
      assert.step(queryParams.settings.join());
      return response({ needs_setup: {} });
    });
    pretender.get("/admin/logs/staff_action_logs.json", () =>
      response({
        staff_action_logs: [
          {
            ...change,
            subject: "enable_badges",
            previous_value: "true",
            new_value: "false",
          },
        ],
      })
    );
    pretender.put("/admin/site_settings/enable_badges", () => response({}));

    await render(<template><AdminRecentChanges /></template>);
    await click("[data-change-id='7'] .admin-recent-changes__revert");

    assert.true(toggles.isOn("enable_badges"));
    assert.verifySteps(["enable_badges"], "asks again what's missing");
  });
});
