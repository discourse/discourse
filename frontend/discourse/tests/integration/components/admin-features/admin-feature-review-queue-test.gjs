import { click, render } from "@ember/test-helpers";
import { module, test } from "qunit";
import AdminFeatureReviewQueue from "discourse/admin/components/admin-feature-review-queue";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import selectKit from "discourse/tests/helpers/select-kit-helper";

module("Integration | Component | AdminFeatureReviewQueue", function (hooks) {
  setupRenderingTest(hooks);

  test("lists today's review queue and refreshes it in place", async function (assert) {
    pretender.handledRequest = (verb, path) => {
      if (["/review", "/review.json"].includes(path.split("?")[0])) {
        assert.step("load");
      }
    };

    await render(<template><AdminFeatureReviewQueue /></template>);
    assert.dom(".review-item").exists();

    await click(".refresh");
    assert.verifySteps(["load", "load"]);
  });

  // parity: review.queue.filters-in-url
  test("keeps the filters in the tab's query params", async function (assert) {
    let requestedStatus;
    pretender.get("/review", (request) => {
      requestedStatus = request.queryParams.status;
      return response({
        reviewables: [],
        meta: {
          status: requestedStatus,
          priority: request.queryParams.priority,
        },
        __rest_serializer: "1",
      });
    });
    const queryParams = { status: "reviewed" };
    const changes = [];
    const onChange = (params) => changes.push(params);
    const status = selectKit(".reviewable-filter:first-of-type .select-kit");

    await render(
      <template>
        <AdminFeatureReviewQueue
          @onChangeQueryParams={{onChange}}
          @queryParams={{queryParams}}
        />
      </template>
    );
    assert.strictEqual(requestedStatus, "reviewed");
    assert.strictEqual(status.header().value(), "reviewed");

    await status.expand();
    await status.selectRowByValue("deleted");
    await click(".reviewable-filters-actions .refresh");

    assert.strictEqual(changes.length, 1);
    assert.strictEqual(changes[0].status, "deleted");
    assert.strictEqual(changes[0].priority, null, "defaults stay out");
    assert.strictEqual(requestedStatus, "deleted");
  });
});
