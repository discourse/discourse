import { click, currentURL, visit } from "@ember/test-helpers";
import { test } from "qunit";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";
import selectKit from "discourse/tests/helpers/select-kit-helper";

acceptance("Review | Queue", function (needs) {
  needs.user({ admin: true });

  let requestedStatus;
  needs.pretender((server, helper) => {
    server.get("/review", (request) => {
      requestedStatus = request.queryParams.status;
      return helper.response({
        reviewables: [],
        meta: { status: requestedStatus },
        __rest_serializer: "1",
      });
    });
  });

  // parity: review.queue.filters-in-url
  test("keeps the filters in the URL", async function (assert) {
    const status = selectKit(".reviewable-filter:first-of-type .select-kit");

    await visit("/review?status=reviewed");
    assert.strictEqual(requestedStatus, "reviewed");
    assert.strictEqual(status.header().value(), "reviewed");

    await status.expand();
    await status.selectRowByValue("deleted");
    await click(".reviewable-filters-actions .refresh");

    assert.true(currentURL().includes("status=deleted"));
    assert.strictEqual(requestedStatus, "deleted");
  });
});
