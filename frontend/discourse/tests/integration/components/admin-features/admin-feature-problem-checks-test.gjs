import { click, render, waitFor } from "@ember/test-helpers";
import { module, test } from "qunit";
import sinon from "sinon";
import AdminFeatureProblemChecks from "discourse/admin/components/admin-feature-problem-checks";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import { i18n } from "discourse-i18n";

module("Integration | Component | AdminFeatureProblemChecks", function (hooks) {
  setupRenderingTest(hooks);

  test("lists today's problem checks in the tab", async function (assert) {
    pretender.get("/admin/problem_checks.json", () =>
      response([
        { id: 1, identifier: "rails_env", status: "passing", ignored: false },
        { id: 2, identifier: "s3_backup", status: "failing", ignored: false },
      ])
    );

    await render(<template><AdminFeatureProblemChecks /></template>);
    await waitFor(".admin-problem-checks__items");

    assert.dom(".admin-problem-checks__items .d-table__body tr").exists({
      count: 2,
    });
  });

  test("says when no checks have run", async function (assert) {
    pretender.get("/admin/problem_checks.json", () => response([]));

    await render(<template><AdminFeatureProblemChecks /></template>);

    assert
      .dom(".admin-config-area-empty-list")
      .hasText(i18n("admin.new_navigation.problems.no_checks"));
    assert.dom(".admin-problem-checks__items").doesNotExist();
  });

  // parity: problem-checks.ignore
  test("ignoring a check reloads the list, so the row offers Watch", async function (assert) {
    let ignored = false;
    pretender.get("/admin/problem_checks.json", () =>
      response([{ id: 2, identifier: "s3_backup", status: "failing", ignored }])
    );
    pretender.put("/admin/problem_checks/2/ignore.json", () => {
      ignored = true;
      return response({});
    });

    await render(<template><AdminFeatureProblemChecks /></template>);
    await waitFor(".admin-problem-checks__items");
    await click(".admin-problem-checks__items .d-table__body .btn");

    assert
      .dom(".admin-problem-checks__items .d-table__body .btn")
      .hasText(i18n("admin.config.problem_checks.watch"));
  });

  // parity: problem-checks.watch
  test("watching an ignored check reloads the list, so the row offers Ignore", async function (assert) {
    let ignored = true;
    pretender.get("/admin/problem_checks.json", () =>
      response([{ id: 2, identifier: "s3_backup", status: "failing", ignored }])
    );
    pretender.put("/admin/problem_checks/2/watch.json", () => {
      ignored = false;
      return response({});
    });

    await render(<template><AdminFeatureProblemChecks /></template>);
    await waitFor(".admin-problem-checks__items");
    await click(".admin-problem-checks__items .d-table__body .btn");

    assert
      .dom(".admin-problem-checks__items .d-table__body .btn")
      .hasText(i18n("admin.config.problem_checks.ignore"));
  });

  // parity: problem-checks.refused
  test("a refused change says why and changes nothing", async function (assert) {
    pretender.get("/admin/problem_checks.json", () =>
      response([
        { id: 2, identifier: "s3_backup", status: "failing", ignored: false },
      ])
    );
    pretender.put("/admin/problem_checks/2/ignore.json", () =>
      response(422, { errors: ["Not this check"] })
    );
    const alert = sinon.stub(this.owner.lookup("service:dialog"), "alert");

    await render(<template><AdminFeatureProblemChecks /></template>);
    await waitFor(".admin-problem-checks__items");
    await click(".admin-problem-checks__items .d-table__body .btn");

    assert.true(alert.calledOnce);
    assert
      .dom(".admin-problem-checks__items .d-table__body .btn")
      .hasText(i18n("admin.config.problem_checks.ignore"));
  });
});
