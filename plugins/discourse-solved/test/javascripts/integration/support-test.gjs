import { tracked } from "@glimmer/tracking";
import { click, find, render, settled, waitFor } from "@ember/test-helpers";
import { module, test } from "qunit";
import sinon from "sinon";
import DialogHolder from "discourse/dialog-holder/components/dialog-holder";
import Category from "discourse/models/category";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import selectKit from "discourse/tests/helpers/select-kit-helper";
import { i18n } from "discourse-i18n";
import SupportSection from "discourse/plugins/discourse-solved/admin/components/dashboard/support";

function buildData(overrides = {}) {
  return {
    category_options: [],
    kpis: {
      resolution_rate: {
        value: 72,
        previous_value: 69,
        report_type: "accepted_solutions",
        report_query: { start_date: "2026-04-01", end_date: "2026-04-30" },
      },
      staff_involvement: { value: 19, previous_value: 25 },
      avg_first_reply: { value: 11100, previous_value: 10620 },
    },
    topic_outcomes: { resolved: 1, in_progress: 0, unanswered: 3 },
    whos_answering: {
      rows: [{ type: "staff", count: 1, share: 100 }],
      total: 1,
    },
    response_time_distribution: {
      buckets: [
        { key: "lt_1h", count: 1, share: 100 },
        { key: "1_4h", count: 0, share: 0 },
        { key: "4_24h", count: 0, share: 0 },
        { key: "gt_24h", count: 0, share: 0 },
      ],
      trend: { direction: "flat", seconds: 0 },
    },
    ...overrides,
  };
}

const startDate = new Date("2026-04-01");
const endDate = new Date("2026-04-30");
module("Integration | Component | Dashboard | Support", function (hooks) {
  setupRenderingTest(hooks);

  // parity: plugin-solved.dashboard.support.ui.rate-limited
  test("retries a rate-limited support request with the selected categories and dates", async function (assert) {
    const alert = sinon.stub(this.owner.lookup("service:dialog"), "alert");
    const data = buildData({
      category_ids: [1],
      category_options: [{ id: 1 }, { id: 2 }],
    });
    const start = tracked(startDate);
    const sectionData = tracked(data);
    const requests = [];
    let resolveRetry;
    const pendingRetry = new Promise((resolve) => (resolveRetry = resolve));
    pretender.get(
      "/admin/plugins/solved/dashboard-support.json",
      ({ queryParams }) => {
        requests.push(queryParams);
        if (requests.length === 2) {
          return pendingRetry;
        }
        if (requests.length === 3) {
          return response(500, {});
        }
        return requests.length === 1 ? response(429, {}) : response(data);
      }
    );

    await render(
      <template>
        <SupportSection
          @data={{sectionData.value}}
          @endDate={{endDate}}
          @startDate={{start.value}}
        />
      </template>
    );
    sectionData.value = { ...data, category_ids: [] };
    start.value = new Date("2026-04-02");
    await settled();
    const retry = ".db-skeleton.--error button";
    assert.dom(retry).exists("a 429 offers an inline retry");
    assert
      .dom(".db-support__filter .select-kit")
      .exists("the category filter remains available");
    const retryClick = click(retry);
    await waitFor(`${retry}:disabled`);
    assert
      .dom(".db-skeleton.--animation [role=status]")
      .exists("the placeholder animates during retry");
    assert
      .dom(".db-section__metrics")
      .doesNotExist("stale metrics stay hidden during retry");
    resolveRetry(response(429, {}));
    await retryClick;
    assert.dom(retry).isNotDisabled("a second 429 lets staff retry again");
    await click(retry);
    assert.true(alert.calledOnce, "only the server error opens a dialog");
    assert
      .dom(".db-section__metrics")
      .doesNotExist("a failed retry keeps stale metrics hidden");
    assert.dom(retry).isNotDisabled("staff can retry after the server error");
    await click(retry);
    assert.strictEqual(requests.length, 4, "each click sent one request");
    assert.deepEqual(requests[1], requests[0], "retry preserves the filters");
    assert.dom("[role=alert]").doesNotExist("the error clears");
    assert
      .dom(".db-section__metrics")
      .exists("the dashboard shows the metrics again");
  });

  // parity: plugin-solved.dashboard.support.ui.renders-positive-resolution-rate-delta
  test("renders a positive resolution-rate delta", async function (assert) {
    const data = buildData();

    await render(
      <template>
        <SupportSection
          @data={{data}}
          @endDate={{endDate}}
          @startDate={{startDate}}
        />
      </template>
    );

    assert
      .dom(".db-section__metric:first-child .db-delta.--pos")
      .hasText("+3%");
  });

  // parity: plugin-solved.dashboard.support.ui.renders-negative-resolution-rate-delta
  test("renders a negative resolution-rate delta", async function (assert) {
    const data = buildData({
      kpis: {
        resolution_rate: { value: 34, previous_value: 43, report_query: {} },
        staff_involvement: { value: 81, previous_value: 62 },
        avg_first_reply: { value: 51720, previous_value: 20520 },
      },
    });

    await render(
      <template>
        <SupportSection
          @data={{data}}
          @endDate={{endDate}}
          @startDate={{startDate}}
        />
      </template>
    );

    assert
      .dom(".db-section__metric:first-child .db-delta.--neg")
      .hasText("-9%");
  });

  // parity: plugin-solved.dashboard.support.ui.renders-stable-tag-metrics-did
  test("renders a stable tag for metrics that did not change", async function (assert) {
    const data = buildData({
      kpis: {
        resolution_rate: { value: 50, previous_value: 50, report_query: {} },
        staff_involvement: { value: 20, previous_value: 20 },
        avg_first_reply: { value: 11100, previous_value: 11100 },
      },
    });

    await render(
      <template>
        <SupportSection
          @data={{data}}
          @endDate={{endDate}}
          @startDate={{startDate}}
        />
      </template>
    );

    assert.dom(".db-section__metrics .db-pill").exists({ count: 3 });
    assert.dom(".db-section__metrics .db-delta").doesNotExist();
  });

  // parity: plugin-solved.dashboard.support.ui.no-delta-stable-tag-previous
  test("shows no delta or stable tag when the previous period has no data", async function (assert) {
    const data = buildData({
      kpis: {
        resolution_rate: { value: 40, previous_value: null, report_query: {} },
        staff_involvement: { value: 30, previous_value: null },
        avg_first_reply: { value: 11100, previous_value: null },
      },
    });

    await render(
      <template>
        <SupportSection
          @data={{data}}
          @endDate={{endDate}}
          @startDate={{startDate}}
        />
      </template>
    );

    assert.dom(".db-section__metrics .db-delta").doesNotExist();
    assert.dom(".db-section__metrics .db-pill").doesNotExist();
  });

  // parity: plugin-solved.dashboard.support.ui.declining-support-resolution-drops-first
  test("shows declining support when resolution drops and first reply slows", async function (assert) {
    const data = {
      category_options: [],
      kpis: {
        resolution_rate: { value: 48, previous_value: 60, report_query: {} },
        staff_involvement: { value: 19, previous_value: 25 },
        avg_first_reply: { value: 15_000, previous_value: 12_000 },
      },
      topic_outcomes: { resolved: 1, in_progress: 0, unanswered: 3 },
      whos_answering: {
        rows: [{ type: "staff", count: 1, share: 100 }],
        total: 1,
      },
      response_time_distribution: {
        buckets: [
          { key: "lt_1h", count: 1, share: 100 },
          { key: "1_4h", count: 0, share: 0 },
          { key: "4_24h", count: 0, share: 0 },
          { key: "gt_24h", count: 0, share: 0 },
        ],
        trend: { direction: "flat", seconds: 0 },
      },
    };

    await render(
      <template>
        <SupportSection
          @data={{data}}
          @endDate={{endDate}}
          @period="custom"
          @startDate={{startDate}}
        />
      </template>
    );
    assert.deepEqual(
      [
        find(".db-section__subintro h3").textContent.trim(),
        find(".db-section__subintro p").textContent.trim(),
      ],
      [
        "Resolution rate and time to first reply have declined in the selected period",
        "Members are getting fewer answers and are waiting longer for their first reply. Investigate the in progress and unanswered topics to make sure members are getting timely responses.",
      ],
      "renders the exact scenario headline and summary"
    );
  });

  // parity: plugin-solved.dashboard.support.ui.placeholder-average-first-reply-unknown
  test("shows a placeholder when the average first reply is unknown", async function (assert) {
    const data = buildData({
      kpis: {
        resolution_rate: { value: 0, previous_value: 0, report_query: {} },
        staff_involvement: { value: 0, previous_value: 0 },
        avg_first_reply: { value: null, previous_value: null },
      },
    });

    await render(
      <template>
        <SupportSection
          @data={{data}}
          @endDate={{endDate}}
          @startDate={{startDate}}
        />
      </template>
    );

    assert.dom(".db-section__metrics").exists();
    assert.dom(".db-section__metrics").includesText("—");
  });

  // parity: plugin-solved.dashboard.support.ui.category-filter-only-more-than
  test("shows the category filter only when more than one support category exists", async function (assert) {
    const single = buildData({
      category_options: [{ id: 1, name: "Support" }],
    });

    await render(
      <template>
        <SupportSection
          @data={{single}}
          @endDate={{endDate}}
          @startDate={{startDate}}
        />
      </template>
    );

    assert.dom(".db-support__filter").doesNotExist("hidden with one category");

    const multiple = buildData({
      category_options: [
        { id: 1, name: "Support" },
        { id: 2, name: "Help" },
      ],
    });

    await render(
      <template>
        <SupportSection
          @data={{multiple}}
          @endDate={{endDate}}
          @startDate={{startDate}}
        />
      </template>
    );

    assert.dom(".db-support__filter").exists("shown with multiple categories");
    assert.dom(".multiple-categories-selector").exists();
  });

  // parity: plugin-solved.dashboard.support.ui.prefills-selector-persisted-category-selection
  test("prefills the selector with the persisted category selection", async function (assert) {
    const data = buildData({
      category_options: [
        { id: 1, name: "Support" },
        { id: 2, name: "Help" },
      ],
      category_ids: [1, 2],
    });

    await render(
      <template>
        <SupportSection
          @data={{data}}
          @endDate={{endDate}}
          @startDate={{startDate}}
        />
      </template>
    );

    assert.strictEqual(
      selectKit(".multiple-categories-selector").header().value(),
      "1,2"
    );
  });

  // parity: plugin-solved.dashboard.support.ui.links-topic-outcomes-rows-filtered
  test("links Topic outcomes rows to the filtered topic list, scoped to the date range and without a category restriction when solved is allowed on all topics", async function (assert) {
    this.siteSettings.allow_solved_on_all_topics = true;

    const data = buildData({ category_options: [], category_ids: [] });

    await render(
      <template>
        <SupportSection
          @data={{data}}
          @endDate={{endDate}}
          @startDate={{startDate}}
        />
      </template>
    );

    const dateRange = `created-after:${moment(startDate).format(
      "YYYY-MM-DD"
    )} created-before:${moment(endDate).add(1, "day").format("YYYY-MM-DD")}`;

    assert
      .dom(".db-support-outcomes__row:nth-child(1) a")
      .hasAttribute(
        "href",
        `/filter?q=${encodeURIComponent(`status:solved ${dateRange}`)}`,
        "resolved links to status:solved with the current date range"
      );
    assert
      .dom(".db-support-outcomes__row:nth-child(2) a")
      .hasAttribute(
        "href",
        `/filter?q=${encodeURIComponent(
          `status:unsolved posts-min:2 ${dateRange}`
        )}`,
        "in progress links to status:unsolved posts-min:2 with the current date range"
      );
    assert
      .dom(".db-support-outcomes__row:nth-child(3) a")
      .hasAttribute(
        "href",
        `/filter?q=${encodeURIComponent(
          `status:unsolved status:noreplies ${dateRange}`
        )}`,
        "unanswered links to status:unsolved status:noreplies with the current date range"
      );
  });

  // parity: plugin-solved.dashboard.support.ui.restricts-topic-outcomes-links-every
  test("restricts Topic outcomes links to every support category when none is selected and solved is not allowed on all topics", async function (assert) {
    this.siteSettings.allow_solved_on_all_topics = false;

    const data = buildData({
      category_options: [
        { id: 1, name: "Bug" },
        { id: 2, name: "Feature" },
      ],
      category_ids: [],
    });

    await render(
      <template>
        <SupportSection
          @data={{data}}
          @endDate={{endDate}}
          @startDate={{startDate}}
        />
      </template>
    );

    assert
      .dom(".db-support-outcomes__row:nth-child(1) a")
      .hasAttribute(
        "href",
        /%3Dcategory%3Abug%2Cfeature/,
        "restricts to every support category when none is selected"
      );
  });

  // parity: plugin-solved.dashboard.support.ui.restricts-topic-outcomes-links-selected
  test("restricts Topic outcomes links to the selected category when one is applied", async function (assert) {
    this.siteSettings.allow_solved_on_all_topics = false;

    const data = buildData({
      category_options: [
        { id: 1, name: "Bug" },
        { id: 3, name: "Meta" },
      ],
      category_ids: [3],
    });

    await render(
      <template>
        <SupportSection
          @data={{data}}
          @endDate={{endDate}}
          @startDate={{startDate}}
        />
      </template>
    );

    assert
      .dom(".db-support-outcomes__row:nth-child(1) a")
      .hasAttribute(
        "href",
        /%3Dcategory%3Ameta(?!%2C)/,
        "restricts to only the selected category"
      );
  });

  // parity: plugin-solved.dashboard.support.ui.exposes-topic-outcomes-rows-focusable
  test("exposes Topic outcomes rows as focusable links, keeping the bar graphic hidden from assistive tech", async function (assert) {
    const data = buildData();

    await render(
      <template>
        <SupportSection
          @data={{data}}
          @endDate={{endDate}}
          @startDate={{startDate}}
        />
      </template>
    );

    assert
      .dom(".db-support-outcomes__bars")
      .doesNotHaveAttribute("role", "no longer collapsed into a single img");
    assert
      .dom(".db-support-outcomes__label")
      .exists({ count: 3 }, "each row renders a focusable label link");
    assert
      .dom(".db-support-outcomes__row:nth-child(1) a")
      .hasAttribute(
        "href",
        `/filter?q=${encodeURIComponent(
          `status:solved created-after:${moment(startDate).format(
            "YYYY-MM-DD"
          )} created-before:${moment(endDate)
            .add(1, "day")
            .format("YYYY-MM-DD")}`
        )}`,
        "resolved links to its full filter query"
      );
    assert
      .dom(".db-support-outcomes__track")
      .hasAttribute(
        "aria-hidden",
        "true",
        "the decorative bar is hidden from assistive tech"
      );
    assert
      .dom(".db-support-outcomes__share")
      .doesNotHaveAttribute(
        "aria-hidden",
        "the count stays exposed to assistive tech"
      );
  });

  // parity: plugin-solved.dashboard.support.ui.summarizes-measurable-metric-reply-time
  test("summarizes the measurable metric when reply time is unavailable", async function (assert) {
    const data = {
      category_options: [],
      kpis: {
        resolution_rate: { value: 72, previous_value: 60, report_query: {} },
        staff_involvement: { value: null, previous_value: null },
        avg_first_reply: { value: null, previous_value: null },
      },
      topic_outcomes: { resolved: 1, in_progress: 0, unanswered: 0 },
      whos_answering: { rows: [], total: 0 },
      response_time_distribution: {
        buckets: [],
        trend: { direction: "flat", seconds: 0 },
      },
    };

    await render(
      <template>
        <SupportSection @data={{data}} @period="last_30_days" />
      </template>
    );

    assert
      .dom(".db-section__subintro")
      .hasText(
        "The resolution rate has improved in the selected period More questions are getting answered."
      );
  });

  // parity: plugin-solved.dashboard.support.ui.improved-resolution-slower-replies-prior
  test("shows improved resolution and slower replies when the prior period has no support activity", async function (assert) {
    const data = {
      category_options: [],
      kpis: {
        resolution_rate: {
          value: 72,
          previous_value: null,
          report_query: {},
        },
        staff_involvement: { value: 50, previous_value: null },
        avg_first_reply: { value: 0, previous_value: null },
      },
      topic_outcomes: { resolved: 1, in_progress: 0, unanswered: 0 },
      whos_answering: { rows: [], total: 0 },
      response_time_distribution: {
        buckets: [],
        trend: { direction: "flat", seconds: 0 },
      },
    };

    await render(
      <template>
        <SupportSection @data={{data}} @period="last_30_days" />
      </template>
    );

    assert
      .dom(".db-section__subintro")
      .hasText(
        "The resolution rate has improved in the selected period More questions are getting answered, but the time to first reply has increased. Check out the unanswered topics to see which you can address."
      );
  });

  // parity: plugin-solved.dashboard.support.ui.no-data-message-no-metric
  test("shows the no-data message when no metric is measurable", async function (assert) {
    const data = {
      category_options: [],
      kpis: {
        resolution_rate: { value: null, previous_value: null },
        staff_involvement: { value: null, previous_value: null },
        avg_first_reply: { value: null, previous_value: null },
      },
      topic_outcomes: { resolved: 0, in_progress: 0, unanswered: 0 },
      whos_answering: { rows: [], total: 0 },
      response_time_distribution: {
        buckets: [],
        trend: { direction: "flat", seconds: 0 },
      },
    };

    await render(
      <template>
        <SupportSection @data={{data}} @period="last_30_days" />
      </template>
    );

    assert
      .dom(".db-section__subintro")
      .hasText(
        "Not enough support activity yet There's no support activity in this period yet. Once topics come in, you'll see how your community is handling them."
      );
  });

  module("with categories to choose from", function (categoryHooks) {
    const SECTION_URL = "/admin/plugins/solved/dashboard-support.json";
    const SAVE_URL =
      "/admin/dashboard/sections/support/settings/categories.json";
    const answering = (value) => ({
      ...buildData().kpis,
      resolution_rate: { value, previous_value: value, report_query: {} },
    });

    categoryHooks.beforeEach(function () {
      this.currentUser.admin = true;
      this.categories = Category.list().slice(0, 2);
      this.data = buildData({
        category_options: this.categories.map(({ id, name }) => ({ id, name })),
      });
      this.periodStart = tracked(startDate);

      this.requests = [];
      pretender.get(SECTION_URL, (request) => {
        this.requests.push(request.queryParams);
        return response(buildData({ kpis: answering(33) }));
      });
      pretender.put(SAVE_URL, (request) => {
        this.saved = JSON.parse(request.requestBody);
        return response({});
      });

      this.renderSection = () =>
        render(
          <template>
            <DialogHolder />
            <SupportSection
              @data={{this.data}}
              @endDate={{endDate}}
              @startDate={{this.periodStart.value}}
            />
          </template>
        );
      this.chooseCategory = async () => {
        const selector = selectKit(".multiple-categories-selector");
        await selector.expand();
        await selector.selectRowByValue(this.categories[0].id);
        await selector.collapse();
      };
    });

    // parity: plugin-solved.dashboard.support.ui.category-refetch
    test("shows and saves the chosen categories once the picker closes", async function (assert) {
      await this.renderSection();
      await this.chooseCategory();

      const { id } = this.categories[0];
      assert.deepEqual(this.requests, [
        {
          start_date: "2026-04-01",
          end_date: "2026-04-30",
          category_ids: `${id}`,
        },
      ]);
      assert.deepEqual(this.saved, { category_ids: [id] });
      assert.dom(".db-section__metric-number").hasText("33%");
    });

    // parity: plugin-solved.dashboard.support.ui.period-keeps-category
    test("another period keeps the chosen categories", async function (assert) {
      await this.renderSection();
      await this.chooseCategory();

      this.periodStart.value = new Date("2026-04-15");
      await settled();

      assert.strictEqual(this.requests.at(-1).start_date, "2026-04-15");
      assert.strictEqual(
        this.requests.at(-1).category_ids,
        `${this.categories[0].id}`
      );
    });

    // parity: plugin-solved.dashboard.support.ui.category-refetch.failed
    test("keeps the shown numbers when the chosen categories can't load", async function (assert) {
      pretender.get(SECTION_URL, () =>
        response(500, { errors: ["Try again later"] })
      );
      await this.renderSection();
      await this.chooseCategory();

      assert.dom(".dialog-body").includesText("Try again later");
      assert.dom(".db-section__metric-number").hasText("72%");
    });

    // parity: plugin-solved.dashboard.support.ui.category-save.failed
    test("says when the choice couldn't be saved", async function (assert) {
      pretender.put(SAVE_URL, () => response(500, {}));
      await this.renderSection();
      await this.chooseCategory();

      const [toast] = this.owner.lookup("service:toasts").activeToasts;
      assert.strictEqual(
        toast.options.data.message,
        i18n("admin.dashboard.sections.support.save_error")
      );
    });
  });
});
