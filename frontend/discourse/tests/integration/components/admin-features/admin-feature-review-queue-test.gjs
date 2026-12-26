import {
  click,
  fillIn,
  render,
  settled,
  waitFor,
  waitUntil,
} from "@ember/test-helpers";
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

    assert.strictEqual(changes.length, 1, "a filter applies at once");
    assert.strictEqual(changes[0].status, "deleted");
    assert.strictEqual(changes[0].priority, null, "defaults stay out");
    assert.strictEqual(requestedStatus, "deleted");

    await click(".reset-filters");
    assert.strictEqual(requestedStatus, "pending");
    assert.strictEqual(changes.length, 2);
    assert.strictEqual(changes[1].status, null);
    assert.dom(".reset-filters").isDisabled();
  });

  test("applies the dates of the other filters", async function (assert) {
    pretender.get("/review", ({ queryParams }) => {
      assert.step(queryParams.from_date || "any");
      return response({
        reviewables: [],
        meta: { status: "pending", from_date: queryParams.from_date },
        __rest_serializer: "1",
      });
    });

    await render(<template><AdminFeatureReviewQueue /></template>);
    await click(".expand-secondary-filters");
    await fillIn(".reviewable-filter.date-range .from input", "2026-01-05");

    assert.verifySteps(["any", "2026-01-05"]);
  });

  test("applies and resets the reason", async function (assert) {
    pretender.get("/review", ({ queryParams }) => {
      assert.step(queryParams.score_type || "any");
      return response({
        reviewables: [],
        meta: {
          status: "pending",
          score_type: queryParams.score_type,
          score_types: [{ id: 3, name: "Spam" }],
        },
        __rest_serializer: "1",
      });
    });
    const reason = selectKit(
      ".reviewable-filter:has(#review-filter-score-type-label) .select-kit"
    );

    await render(<template><AdminFeatureReviewQueue /></template>);
    await click(".expand-secondary-filters");
    await reason.expand();
    await reason.selectRowByValue(3);
    await click(".reset-filters");

    assert.verifySteps(["any", "3", "any"]);
  });

  test("shows who claimed the topics of a link", async function (assert) {
    pretender.get("/review", ({ queryParams }) =>
      response({
        reviewables: [],
        meta: { status: "pending", claimed_by: queryParams.claimed_by },
        __rest_serializer: "1",
      })
    );
    this.siteSettings.reviewable_claiming = "optional";
    const queryParams = { claimed_by: "sam" };

    await render(
      <template>
        <AdminFeatureReviewQueue @queryParams={{queryParams}} />
      </template>
    );
    await click(".expand-secondary-filters");

    assert.dom(".reviewable-filter.claimed-by").includesText("sam");
  });

  test("ignores a slower answer to earlier filters", async function (assert) {
    const answers = [];
    pretender.get("/review", ({ queryParams: { status } }) => {
      const answer = response({
        reviewables: [],
        meta: { status },
        __rest_serializer: "1",
      });
      return status === "pending"
        ? answer
        : new Promise((resolve) => answers.push(() => resolve(answer)));
    });
    const status = selectKit(".reviewable-filter:first-of-type .select-kit");
    const pick = async (value, count) => {
      status.expand();
      await waitFor(`.select-kit-row[data-value="${value}"]`);
      status.selectRowByValue(value);
      await waitUntil(() => answers.length === count);
    };

    await render(<template><AdminFeatureReviewQueue /></template>);
    await pick("deleted", 1);
    await pick("ignored", 2);
    answers[1]();
    answers[0]();
    await settled();

    assert.strictEqual(status.header().value(), "ignored");
  });
});
