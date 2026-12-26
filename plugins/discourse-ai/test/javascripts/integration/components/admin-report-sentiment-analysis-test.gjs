import Service from "@ember/service";
import { click, render } from "@ember/test-helpers";
import { module, test } from "qunit";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import AdminReportSentimentAnalysis from "discourse/plugins/discourse-ai/discourse/components/admin-report-sentiment-analysis";

class RouterStub extends Service {
  currentRoute = { name: "admin.dashboardSentiment", queryParams: {} };
  transitions = [];

  transitionTo(_name, { queryParams } = {}) {
    this.transitions.push(queryParams);
  }

  on() {}
  off() {}
}

const REPORT = {
  type: "sentiment_analysis",
  start_date: "2026-11-20",
  end_date: "2026-12-20",
  labels: ["Positive", "Neutral", "Negative"],
  available_filters: [
    { id: "group_by", default: "category" },
    { id: "sort_by", default: "size" },
  ],
  data: [
    {
      category_name: "Feedback",
      positive_count: 6,
      negative_count: 1,
      total_count: 10,
    },
    {
      category_name: "Support",
      positive_count: 2,
      negative_count: 3,
      total_count: 5,
    },
  ],
};

module(
  "Integration | Component | AdminReportSentimentAnalysis",
  function (hooks) {
    setupRenderingTest(hooks);

    hooks.beforeEach(function () {
      this.owner.unregister("service:router");
      this.owner.register("service:router", RouterStub);
    });

    // parity: plugin-ai.pbc.sentiment-report
    test("lists one row per group and opens its posts on click", async function (assert) {
      let postsQuery;
      pretender.get("/discourse-ai/sentiment/posts", (request) => {
        postsQuery = request.queryParams;
        return response({
          posts: [
            {
              post_id: 1,
              topic_id: 1,
              topic_title: "Great feature",
              username: "bob",
              excerpt: "Love it",
              sentiment: "positive",
              created_at: "2026-12-01T00:00:00Z",
            },
          ],
          has_more: false,
          next_offset: 1,
        });
      });

      await render(
        <template><AdminReportSentimentAnalysis @model={{REPORT}} /></template>
      );

      assert
        .dom(".sentiment-analysis-table__row")
        .exists({ count: 2 }, "one row per group");
      assert
        .dom(
          ".sentiment-analysis-table__row:first-child .sentiment-analysis-table__title"
        )
        .hasText("Feedback");
      assert
        .dom(
          ".sentiment-analysis-table__row:first-child .sentiment-analysis-table__total-score"
        )
        .hasText("10");
      assert
        .dom(
          ".sentiment-analysis-table__row:first-child .sentiment-horizontal-bar__neutral"
        )
        .hasText("3", "neutral is the remainder of the total");

      await click(".sentiment-analysis-table__row:first-child");

      assert.deepEqual(
        [postsQuery.group_by, postsQuery.group_value],
        ["category", "Feedback"],
        "requests the posts of the clicked group"
      );
      assert
        .dom(".admin-report-sentiment-analysis__selected-chart")
        .exists("shows the chart of the clicked group");
      assert
        .dom("li[data-filter-type='positive']")
        .hasText(/\(6\)/, "filters show the group's counts");
      assert
        .dom(".admin-report-sentiment-analysis-details__post-score")
        .hasAttribute("data-sentiment-score", "positive", "lists the posts");
    });
  }
);
