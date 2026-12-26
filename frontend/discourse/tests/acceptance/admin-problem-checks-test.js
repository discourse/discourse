import { click, visit } from "@ember/test-helpers";
import { test } from "qunit";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";

acceptance("Admin | Problem checks", function (needs) {
  let trackers, requests, refused;

  needs.user({ admin: true });
  needs.hooks.beforeEach(() => {
    requests = [];
    refused = false;
    trackers = [
      { id: 1, identifier: "rails_env", status: "passing", ignored: false },
      { id: 2, identifier: "s3_backup", status: "failing", ignored: true },
    ];
  });
  needs.pretender((server, helper) => {
    server.get("/admin/problem_checks.json", () => helper.response(trackers));
    server.put("/admin/problem_checks/:id/:action", (request) => {
      requests.push(request.url);
      if (refused) {
        return helper.response(422, { errors: ["Not this check"] });
      }
      const tracker = trackers.find((t) => t.id === +request.params.id);
      tracker.ignored = request.params.action === "ignore.json";
      return helper.response({ success: "OK" });
    });
  });

  // parity: problem-checks.list
  test("lists every check with its status", async function (assert) {
    await visit("/admin/problem-checks");

    assert.dom(".admin-problem-checks__items .d-table__body tr").exists({
      count: 2,
    });
    assert.dom("tr.--passing").includesText("rails_env");
    assert.dom("tr.--failing").includesText("s3_backup");
  });

  // parity: problem-checks.ignore
  // parity: problem-checks.watch
  test("ignores a watched check and watches an ignored one", async function (assert) {
    await visit("/admin/problem-checks");

    await click("tr.--passing .btn");
    await click("tr.--failing .btn");

    assert.deepEqual(requests, [
      "/admin/problem_checks/1/ignore.json",
      "/admin/problem_checks/2/watch.json",
    ]);
    assert.dom("tr.--passing .btn").hasText("Watch");
    assert.dom("tr.--failing .btn").hasText("Ignore");
  });

  // parity: problem-checks.refused
  test("a refused change says why and changes nothing", async function (assert) {
    refused = true;
    await visit("/admin/problem-checks");

    await click("tr.--passing .btn");
    assert.dom(".dialog-body").includesText("Not this check");
    assert.dom("tr.--passing .btn").hasText("Ignore");
  });
});
