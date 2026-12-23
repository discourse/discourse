import { click, currentURL, visit } from "@ember/test-helpers";
import { test } from "qunit";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";

const TAB = "/admin/features/advanced/problem-checks/checks";

function problemChecks(needs, state) {
  needs.hooks.beforeEach(() => {
    state.checks = [
      {
        id: 1,
        identifier: "smtp_check",
        target: "__NULL__",
        status: "failing",
        ignored: false,
      },
    ];
    state.ignored = [];
  });
  needs.pretender((server, helper) => {
    server.get("/admin/problem_checks.json", () =>
      helper.response(state.checks)
    );
    server.put("/admin/problem_checks/:id/ignore.json", (request) => {
      state.ignored.push(request.params.id);
      state.checks = state.checks.map((check) => ({ ...check, ignored: true }));
      return helper.response({});
    });
    server.get("/admin/features/registry.json", () =>
      helper.response({
        adminFeatures: { redirects: [] },
        adminTabSettings: {},
      })
    );
  });
}

acceptance(
  "Admin - Problem checks feature, new navigation off",
  function (needs) {
    needs.user({ admin: true });
    problemChecks(needs, {});

    test("today's problem checks page stays", async function (assert) {
      await visit("/admin/problem-checks");

      assert.strictEqual(currentURL(), "/admin/problem-checks");
      assert.dom(".admin-problem-checks__items").includesText("smtp_check");
      assert.dom(".admin-feature-tab").doesNotExist();
    });
  }
);

acceptance(
  "Admin - Problem checks feature, new navigation on",
  function (needs) {
    const state = {};

    needs.user({ admin: true });
    needs.settings({ admin_new_navigation: true });
    problemChecks(needs, state);

    test("the Checks tab lists the checks in place", async function (assert) {
      await visit(TAB);

      assert.strictEqual(currentURL(), TAB);
      assert.dom(".admin-feature-tab__page").doesNotExist();
      assert
        .dom(
          ".admin-feature-tab[data-tab-id='checks'] .admin-problem-checks__items"
        )
        .includesText("smtp_check");

      await click(".admin-problem-checks__items .btn");

      assert.deepEqual(state.ignored, ["1"]);
      assert
        .dom(".admin-problem-checks__items .btn")
        .hasText("Watch", "the list reloads after ignoring");
    });

    test("the Checks tab says when none have run", async function (assert) {
      state.checks = [];

      await visit(TAB);

      assert
        .dom(".admin-feature-tab .admin-config-area-empty-list")
        .hasText("No checks have run yet.");
    });

    test("today's problem checks URL opens the tab", async function (assert) {
      await visit("/admin/problem-checks");

      assert.strictEqual(currentURL(), TAB);
      assert.dom(".admin-feature-tab .admin-problem-checks__items").exists();
    });
  }
);
