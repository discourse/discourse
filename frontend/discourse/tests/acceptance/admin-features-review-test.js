import { click, currentURL, visit } from "@ember/test-helpers";
import { test } from "qunit";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import {
  acceptance,
  loggedInUser,
  publishToMessageBus,
} from "discourse/tests/helpers/qunit-helpers";
import selectKit from "discourse/tests/helpers/select-kit-helper";

const QUEUE_TAB = "/admin/features/moderation/review/queue";
const SETTINGS_TAB = "/admin/features/moderation/review/settings";
const EMBED = ".admin-feature-tab__page-embed";

// The query params of the last request for the review queue.
function queueRequest() {
  return pretender.handledRequests
    .filter(({ url }) => url.split("?")[0] === "/review")
    .at(-1)?.queryParams;
}

function review(needs) {
  let requestBody;

  needs.hooks.beforeEach(() => {
    requestBody = null;
  });
  needs.pretender((server, helper) => {
    server.put("/review/settings", (request) => {
      requestBody = decodeURIComponent(request.requestBody);
      return helper.response({});
    });
    server.get("/permalink-check.json", () =>
      helper.response({
        found: false,
        html: "<div class='page-not-found'>not found</div>",
      })
    );
    server.get("/admin/features/registry.json", () =>
      helper.response({
        adminFeatures: { features: [], tabs: [], redirects: [] },
        adminTabSettings: {},
      })
    );
  });

  return () => requestBody;
}

acceptance("Admin - Review feature, new navigation off", function (needs) {
  needs.user({ admin: true });
  review(needs);

  test("review settings stay at /review/settings, and the tab is not found", async function (assert) {
    await visit("/review/settings");

    assert.strictEqual(currentURL(), "/review/settings");
    assert.dom(".reviewable-settings").exists();
    assert.dom(".admin-feature-tab").doesNotExist();

    await visit(SETTINGS_TAB);

    assert.dom(".page-not-found").exists();
    assert.dom(".reviewable-settings").doesNotExist();
  });

  test("the review queue stays at /review, and the Queue tab is not found", async function (assert) {
    await visit("/review?status=reviewed");

    assert.strictEqual(currentURL(), "/review?status=reviewed");
    assert.dom(".reviewable .review-item").exists();
    assert.dom(".admin-feature-tab").doesNotExist();

    await visit(QUEUE_TAB);

    assert.dom(".page-not-found").exists();
    assert.dom(".review-item").doesNotExist();
  });
});

acceptance("Admin - Review feature, new navigation on", function (needs) {
  needs.user({ admin: true });
  needs.settings({ admin_new_navigation: true });
  const requestBody = review(needs);

  test("the Settings tab shows today's priorities in place", async function (assert) {
    await visit(SETTINGS_TAB);

    assert.strictEqual(currentURL(), SETTINGS_TAB);
    assert
      .dom(`${EMBED} .reviewable-score-type:nth-of-type(1) .title`)
      .hasText("Off-Topic");
    assert.dom(".admin-feature-tab__legacy").doesNotExist();

    const priority = selectKit(
      ".reviewable-score-type:nth-of-type(1) .combo-box"
    );
    await priority.expand();
    await priority.selectRowByValue(10);
    await click(".save-settings");

    assert.dom(`${EMBED} .reviewable-settings .saved`).exists();
    assert.strictEqual(
      requestBody(),
      "reviewable_priorities[3]=10&reviewable_priorities[4]=5"
    );
  });

  test("/review/settings and the review nav's Settings link open the tab", async function (assert) {
    await visit("/review/settings");

    assert.strictEqual(currentURL(), SETTINGS_TAB);
    assert.dom(`${EMBED} .reviewable-settings`).exists();

    await visit("/review");
    await click(".reviewable-title a[href='/review/settings']");

    assert.strictEqual(currentURL(), SETTINGS_TAB);
  });

  test("the Queue tab shows today's review queue in place", async function (assert) {
    await visit(QUEUE_TAB);

    assert.strictEqual(currentURL(), QUEUE_TAB);
    assert.dom(`${EMBED} .reviewable .review-item`).exists();
    assert.dom(`${EMBED} .reviewable-filters`).exists();
    assert.dom(".admin-feature-tab__legacy").doesNotExist();
  });

  test("the Queue tab reads and writes its filters in its URL", async function (assert) {
    // Like the server, the response's meta says which filters it applied.
    pretender.get("/review", (request) => {
      const { status, sort_order, topic_id } = request.queryParams;
      return response({
        reviewables: [],
        meta: { status, sort_order, topic_id },
        __rest_serializer: "1",
      });
    });
    const status = selectKit(".reviewable-filter:first-of-type .select-kit");

    await visit(`${QUEUE_TAB}?status=reviewed&topic_id=12`);

    assert.strictEqual(queueRequest().status, "reviewed");
    assert.strictEqual(queueRequest().topic_id, "12");
    assert.strictEqual(queueRequest().sort_order, "created_at");
    assert.strictEqual(status.header().value(), "reviewed");

    await status.expand();
    await status.selectRowByValue("deleted");
    await click(".reviewable-filters-actions .refresh");

    assert.strictEqual(queueRequest().status, "deleted");
    assert.strictEqual(
      currentURL(),
      `${QUEUE_TAB}?sort_order=score&status=deleted&topic_id=12`,
      "filters at their default stay out of the URL"
    );

    await status.expand();
    await status.selectRowByValue("pending");
    await click(".reviewable-filters-actions .refresh");

    assert.strictEqual(queueRequest().status, "pending");
    assert.false(currentURL().includes("status="), "the default status");
  });

  test("the Queue tab follows the reviewable updates on the message bus", async function (assert) {
    await visit(QUEUE_TAB);

    assert.dom(".review-item[data-reviewable-id='1234']").exists();
    assert
      .dom(".review-item[data-reviewable-id='1234']")
      .doesNotHaveClass("reviewable-stale");

    await publishToMessageBus(`/reviewable_counts/${loggedInUser().id}`, {
      updates: { 1234: { last_performing_username: "eviltrout" } },
    });

    assert
      .dom(".review-item[data-reviewable-id='1234']")
      .hasClass("reviewable-stale");
  });

  test("/review stays today's review queue", async function (assert) {
    await visit("/review?status=reviewed");

    assert.strictEqual(currentURL(), "/review?status=reviewed");
    assert.strictEqual(queueRequest().status, "reviewed");
    assert.dom(".reviewable .review-item").exists();
    assert.dom(".admin-feature-tab").doesNotExist();
  });
});

acceptance(
  "Admin - Review feature, new navigation on, moderator",
  function (needs) {
    needs.user({ admin: false, moderator: true });
    needs.settings({ admin_new_navigation: true });
    review(needs);

    test("the Queue tab shows today's review queue in place", async function (assert) {
      await visit(QUEUE_TAB);

      assert.strictEqual(currentURL(), QUEUE_TAB);
      assert.dom(`${EMBED} .reviewable .review-item`).exists();
    });
  }
);
