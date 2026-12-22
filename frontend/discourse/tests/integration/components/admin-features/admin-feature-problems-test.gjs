import { getOwner } from "@ember/owner";
import { click, render } from "@ember/test-helpers";
import { module, test } from "qunit";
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
    pretender.post("/admin/dashboard/problems.json", () =>
      response({ problems: this.problems })
    );
  });

  test("the problems stay when they can't be checked again", async function (assert) {
    await render(<template><AdminFeatureProblems /></template>);
    pretender.post("/admin/dashboard/problems.json", () =>
      response(422, { errors: ["Checks are busy"] })
    );
    await click("[data-test-site-advice-refresh]");

    assert
      .dom(".admin-feature-problems__error")
      .includesText("Checks are busy");
    assert.dom("[data-test-site-advice-problem]").exists({ count: 2 });
  });

  test("doesn't claim that all is well when the checks can't load", async function (assert) {
    pretender.post("/admin/dashboard/problems.json", () =>
      response(422, { errors: ["Checks are busy"] })
    );
    await render(<template><AdminFeatureProblems /></template>);

    assert
      .dom(".admin-feature-problems__error")
      .includesText("Checks are busy");
    assert.dom(".admin-config-area-empty-list").doesNotExist();

    pretender.post("/admin/dashboard/problems.json", () =>
      response({ problems: this.problems })
    );
    await click(".admin-feature-problems__retry");

    assert.dom(".admin-feature-problems__error").doesNotExist();
    assert.dom("[data-test-site-advice-problem]").exists({ count: 2 });
  });
});
