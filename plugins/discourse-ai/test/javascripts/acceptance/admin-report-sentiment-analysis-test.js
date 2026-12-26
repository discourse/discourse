import { click, currentURL, findAll, visit } from "@ember/test-helpers";
import { test } from "qunit";
import { SCHEMA_VERSION } from "discourse/admin/models/report";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";

const REPORT = "/admin/reports/sentiment_analysis";
const DETAILS = ".admin-report-sentiment-analysis-details";

const post = (id, topic_title, sentiment) => ({
  post_id: id,
  topic_id: id,
  topic_title,
  sentiment,
  username: "bob",
  excerpt: "",
  created_at: "2026-12-01T00:00:00Z",
});

acceptance("Discourse AI - sentiment analysis report", function (needs) {
  needs.user({ admin: true });

  let requests;

  needs.hooks.beforeEach(() => (requests = []));

  needs.pretender((server, helper) => {
    server.get("/admin/reports/bulk", () =>
      helper.response({
        reports: [
          {
            type: "sentiment_analysis",
            title: "Sentiment analysis",
            modes: ["sentiment_analysis"],
            start_date: "2026-11-20",
            end_date: "2026-12-20",
            dates_filtering: true,
            labels: ["Positive", "Neutral", "Negative"],
            available_filters: [
              { id: "group_by", type: "list", default: "category" },
              { id: "sort_by", type: "list", default: "size" },
            ],
            data: [
              {
                category_name: "Feedback",
                positive_count: 1,
                negative_count: 1,
                total_count: 2,
              },
              {
                category_name: "Support",
                positive_count: 2,
                negative_count: 3,
                total_count: 5,
              },
            ],
            report_key: `reports:sentiment_analysis:start:end:[:prev_period]:50:${SCHEMA_VERSION}`,
          },
        ],
      })
    );
    server.get("/discourse-ai/sentiment/posts", (request) => {
      requests.push(request.queryParams.group_value);
      return helper.response({
        posts: [post(1, "Love it", "positive"), post(2, "Slow", "negative")],
        has_more: false,
        next_offset: 2,
      });
    });
  });

  const listedPosts = () =>
    findAll(`${DETAILS} .title`).map((title) => title.textContent.trim());

  // parity: plugin-ai.sentiment-report.group-in-url
  test("the URL opens a group's posts, and going back lists every group", async function (assert) {
    await visit(`${REPORT}?selectedChart=Support`);

    assert.deepEqual(requests, ["Support"]);
    assert.deepEqual(listedPosts(), ["Love it", "Slow"]);

    await click(
      ".admin-report-sentiment-analysis__selected-chart-actions .btn-flat"
    );

    assert.false(currentURL().includes("selectedChart"));
    assert.dom(".sentiment-analysis-table__row").exists({ count: 2 });

    await click(".sentiment-analysis-table__row");

    assert.true(currentURL().includes("selectedChart=Feedback"));
  });

  // parity: plugin-ai.sentiment-report.filter-posts
  test("shows only the posts with a chosen sentiment", async function (assert) {
    await visit(`${REPORT}?selectedChart=Feedback`);
    await click("[data-filter-type='negative'] button");

    assert.deepEqual(listedPosts(), ["Slow"]);
    assert.dom("[data-filter-type='negative'] button").hasClass("active");
  });
});
