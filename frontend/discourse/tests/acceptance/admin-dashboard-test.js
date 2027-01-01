import { click, visit } from "@ember/test-helpers";
import { test } from "qunit";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";
import { i18n } from "discourse-i18n";

acceptance("Admin - Dashboard - Site advice and failures", function (needs) {
  const PROBLEM = "[data-test-site-advice-problem='7']";

  needs.user({ admin: true });
  needs.pretender((server, helper) => {
    server.get("/admin/dashboard.json", () =>
      helper.response({
        sections: [],
        configuration: { sections: [{ id: "search", visible: false }] },
        problems: [{ id: 7, priority: "low", message: "Set a logo" }],
      })
    );
  });

  // parity: dashboard.load.failed
  test("says when the dashboard can't be loaded", async function (assert) {
    pretender.get("/admin/dashboard.json", () => response(500, {}));
    await visit("/admin");

    assert.dom(".db-main__error").hasText(i18n("admin.dashboard.fetch_error"));
  });

  // parity: dashboard.advice.stored
  test("shows the stored problems, and only refreshing runs the checks", async function (assert) {
    pretender.post("/admin/dashboard/problems.json", () => {
      assert.step("runs the checks");
      return response({ problems: [] });
    });
    await visit("/admin");

    assert.dom(PROBLEM).exists();
    assert.verifySteps([]);

    await click("[data-test-site-advice-refresh]");

    assert.dom(PROBLEM).doesNotExist();
    assert.verifySteps(["runs the checks"]);
  });

  // parity: dashboard.advice.dismiss.refused
  // parity: dashboard.advice.refresh.failed
  test("a notice stays when it can't be dismissed or checked again", async function (assert) {
    pretender.delete("/admin/admin_notices/7", () =>
      response(422, { errors: ["Still a problem"] })
    );
    pretender.post("/admin/dashboard/problems.json", () =>
      response(422, { errors: ["Checks are busy"] })
    );
    await visit("/admin");

    await click(`${PROBLEM} [data-test-site-advice-ignore]`);
    assert.dom(".dialog-body").includesText("Still a problem");
    await click(".dialog-footer .btn-primary");

    await click("[data-test-site-advice-refresh]");
    assert.dom(".dialog-body").includesText("Checks are busy");
    assert.dom(PROBLEM).includesText("Set a logo");
  });

  // parity: dashboard.configure.refused
  test("a section is switched back when the change is refused", async function (assert) {
    pretender.put("/admin/dashboard/configuration.json", () =>
      response(422, { errors: ["Not now"] })
    );
    await visit("/admin");
    await click(".db-configure-trigger");
    await click(".db-configure .d-toggle-switch__checkbox");

    assert.dom(".dialog-body").includesText("Not now");
    assert
      .dom(".db-configure .d-toggle-switch__checkbox")
      .hasAria("checked", "false");
  });
});
