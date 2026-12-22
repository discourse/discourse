import { getOwner } from "@ember/owner";
import { click, render } from "@ember/test-helpers";
import { module, test } from "qunit";
import sinon from "sinon";
import AdminFeatureProblems from "discourse/admin/components/admin-feature-problems";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import {
  logIn,
  updateCurrentUser,
} from "discourse/tests/helpers/qunit-helpers";
import { i18n } from "discourse-i18n";

const problem = (id, priority, message) => ({ id, priority, message });

module("Integration | Component | AdminFeatureProblems", function (hooks) {
  setupRenderingTest(hooks);

  hooks.beforeEach(function () {
    logIn(getOwner(this));
    updateCurrentUser({ admin: true });
    this.problems = [
      problem(1, "low", "Hostname is localhost"),
      problem(2, "high", "STARTTLS is off"),
    ];
    pretender.post("/admin/dashboard/problems.json", () =>
      response({ problems: this.problems })
    );
  });

  test("lists the problems, most urgent first", async function (assert) {
    await render(<template><AdminFeatureProblems /></template>);

    assert
      .dom("[data-test-site-advice-problem]:first-child")
      .includesText("STARTTLS is off");
    assert.dom("[data-test-site-advice-problem]").exists({ count: 2 });
  });

  test("says when nothing needs attention", async function (assert) {
    this.problems = [];
    await render(<template><AdminFeatureProblems /></template>);

    assert
      .dom(".admin-config-area-empty-list__title")
      .hasText(i18n("admin.new_navigation.problems.empty"));
  });

  test("dismissing a problem removes it", async function (assert) {
    pretender.delete("/admin/admin_notices/2", () => response({}));
    await render(<template><AdminFeatureProblems /></template>);

    await click(
      "[data-test-site-advice-problem='2'] [data-test-site-advice-ignore]"
    );

    assert.dom("[data-test-site-advice-problem='2']").doesNotExist();
    assert.dom("[data-test-site-advice-problem='1']").exists();
  });

  // parity: dashboard.advice.dismiss.refused
  test("a failed dismiss keeps the problem and says why next to it", async function (assert) {
    pretender.delete("/admin/admin_notices/2", () =>
      response(422, { errors: ["Notice is gone"] })
    );
    await render(<template><AdminFeatureProblems /></template>);

    await click(
      "[data-test-site-advice-problem='2'] [data-test-site-advice-ignore]"
    );

    assert
      .dom("[data-test-site-advice-problem='2'] .db-site-advice__error")
      .includesText("Notice is gone");
    assert
      .dom("[data-test-site-advice-problem='1'] .db-site-advice__error")
      .doesNotExist();
  });

  // parity: dashboard.advice.refresh.failed
  test("the problems stay when they can't be checked again", async function (assert) {
    const alert = sinon.stub(this.owner.lookup("service:dialog"), "alert");
    await render(<template><AdminFeatureProblems /></template>);
    pretender.post("/admin/dashboard/problems.json", () =>
      response(422, { errors: ["Checks are busy"] })
    );
    await click("[data-test-site-advice-refresh]");

    assert.true(alert.calledOnce);
    assert.dom("[data-test-site-advice-problem]").exists({ count: 2 });
  });

  test("doesn't claim that all is well when the checks can't load", async function (assert) {
    pretender.post("/admin/dashboard/problems.json", () =>
      response(422, { errors: ["Checks are busy"] })
    );
    await render(<template><AdminFeatureProblems /></template>);

    assert.dom(".admin-load-error").includesText("Checks are busy");
    assert.dom(".admin-config-area-empty-list").doesNotExist();

    pretender.post("/admin/dashboard/problems.json", () =>
      response({ problems: this.problems })
    );
    await click(".admin-load-error .btn-primary");

    assert.dom(".admin-load-error").doesNotExist();
    assert.dom("[data-test-site-advice-problem]").exists({ count: 2 });
  });
});
