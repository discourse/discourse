import { click, currentURL, visit } from "@ember/test-helpers";
import { test } from "qunit";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";
import { i18n } from "discourse-i18n";

const TAB = "/admin/features/advanced/problem-checks/problems";

function problems(needs, state) {
  needs.hooks.beforeEach(() => {
    state.problems = [
      { id: 1, message: "Your SMTP is down.", priority: "high" },
      { id: 2, message: "A plugin is outdated.", priority: "low" },
    ];
    state.ignored = [];
  });
  needs.pretender((server, helper) => {
    server.post("/admin/dashboard/problems.json", () =>
      helper.response({ problems: state.problems })
    );
    server.get("/admin/problem_checks.json", () => helper.response([]));
    server.delete("/admin/admin_notices/:id", (request) => {
      state.ignored.push(request.params.id);
      return helper.response({});
    });
    server.get("/admin/features/registry.json", () =>
      helper.response({
        adminFeatures: { features: [], tabs: [], redirects: [] },
        adminTabSettings: {},
      })
    );
  });
}

acceptance("Admin - Problems feature, new navigation on", function (needs) {
  const state = {};

  needs.user({ admin: true });
  needs.settings({ admin_new_navigation: true });
  problems(needs, state);

  test("the Problems tab lists what needs attention in place", async function (assert) {
    await visit(TAB);

    assert.strictEqual(currentURL(), TAB);
    assert.dom(".admin-feature-tab__page").doesNotExist();
    assert
      .dom(
        ".admin-feature-tab[data-tab-id='problems'] .db-site-advice__item[data-test-site-advice-problem='1']"
      )
      .includesText("Your SMTP is down.");
    assert.dom(".db-site-advice__item").exists({ count: 2 });

    await click(
      "[data-test-site-advice-problem='2'] [data-test-site-advice-ignore]"
    );

    assert.deepEqual(state.ignored, ["2"]);
    assert.dom(".db-site-advice__item").exists({ count: 1 });
  });

  test("with no problems it says so, and refreshes", async function (assert) {
    state.problems = [];

    await visit(TAB);

    assert
      .dom(".admin-feature-tab .admin-config-area-empty-list")
      .includesText(i18n("admin.new_navigation.problems.empty"));

    state.problems = [{ id: 3, message: "New advice.", priority: "low" }];
    await click(".admin-config-area-empty-list .btn");

    assert.dom(".db-site-advice__item").includesText("New advice.");
  });

  test("today's problem checks page still opens the Checks tab's page", async function (assert) {
    await visit("/admin/problem-checks");

    assert.strictEqual(currentURL(), "/admin/problem-checks");
  });
});

acceptance(
  "Admin - Problems feature, new navigation on, moderator",
  function (needs) {
    const state = {};

    needs.user({ admin: false, moderator: true });
    needs.settings({ admin_new_navigation: true });
    problems(needs, state);

    test("the Problems tab lists them without ignoring", async function (assert) {
      await visit(TAB);

      assert.dom(".admin-feature-tab .db-site-advice__item").exists({
        count: 2,
      });
      assert.dom("[data-test-site-advice-ignore]").doesNotExist();
    });
  }
);
