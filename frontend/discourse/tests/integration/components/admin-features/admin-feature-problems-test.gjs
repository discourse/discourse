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
    pretender.get("/admin/dashboard.json", () =>
      response({ problems: this.problems })
    );
  });

  test("shows the stored problems, and runs the checks to refresh", async function (assert) {
    pretender.post("/admin/dashboard/problems.json", () => {
      assert.step("runs the checks");
      return response({ problems: [this.problems[0]] });
    });
    await render(<template><AdminFeatureProblems /></template>);

    assert.dom("[data-test-site-advice-problem]").exists({ count: 2 });
    assert.verifySteps([]);

    await click("[data-test-site-advice-refresh]");

    assert.dom("[data-test-site-advice-problem]").exists({ count: 1 });
    assert.verifySteps(["runs the checks"]);
  });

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

  test("doesn't claim that all is well when the problems can't load", async function (assert) {
    pretender.get("/admin/dashboard.json", () =>
      response(422, { errors: ["The site is busy"] })
    );
    await render(<template><AdminFeatureProblems /></template>);

    assert.dom(".admin-load-error").includesText("The site is busy");
    assert.dom(".admin-config-area-empty-list").doesNotExist();

    pretender.get("/admin/dashboard.json", () =>
      response({ problems: this.problems })
    );
    await click(".admin-load-error .btn-primary");

    assert.dom(".admin-load-error").doesNotExist();
    assert.dom("[data-test-site-advice-problem]").exists({ count: 2 });
  });
});
