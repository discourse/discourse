import { tracked } from "@glimmer/tracking";
import { click, render, settled } from "@ember/test-helpers";
import { module, test } from "qunit";
import DashboardEngagement from "discourse/admin/components/dashboard/engagement";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";

module("Integration | Component | Dashboard | Engagement", function (hooks) {
  setupRenderingTest(hooks);

  const start = new Date("2026-04-01");
  const end = new Date("2026-04-30");
  const reportQuery = { start_date: "2026-04-01", end_date: "2026-04-30" };

  const engagement = {
    kpis: [
      {
        type: "dau_mau",
        value: 21.6,
        percent_change: 1.9,
        report_type: "dau_by_mau",
        report_query: reportQuery,
      },
      {
        type: "daily_engaged_users",
        value: 150,
        percent_change: -5,
        report_type: "daily_engaged_users",
        report_query: reportQuery,
      },
      {
        type: "new_signups",
        value: 248,
        percent_change: 9,
        report_type: "signups",
        report_query: reportQuery,
      },
    ],
  };

  // parity: dashboard.engagement.filters.retry
  test("rate-limited filtered reports can be retried independently", async function (assert) {
    const startDate = tracked(start);
    const filtered = tracked({
      ...engagement,
      posters: { category_ids: [1] },
      activity_by_category: { category_ids: [1] },
    });
    const requests = [];
    for (const report of ["activity_by_category", "posters_by_member_type"]) {
      pretender.get(`/admin/reports/${report}.json`, () => {
        requests.push(report);
        return requests.length <= 2
          ? response(429, {})
          : response({ report: { data: [], total: 0 } });
      });
    }

    await render(
      <template>
        <DashboardEngagement
          @endDate={{end}}
          @engagement={{filtered.value}}
          @startDate={{startDate.value}}
        />
      </template>
    );
    startDate.value = new Date(2026, 3, 2);
    await settled();
    assert.deepEqual(
      requests,
      [],
      "matching section filters need no extra requests"
    );
    filtered.value = { ...engagement, posters: {}, activity_by_category: {} };
    startDate.value = new Date(2026, 3, 3);
    await settled();
    assert
      .dom("[role=alert] button")
      .exists({ count: 2 }, "each report offers a retry");
    await click(".db-activity [role=alert] button");
    assert.dom(".db-activity [role=alert]").doesNotExist("activity recovered");
    assert
      .dom(".db-whos-posting [role=alert]")
      .exists("the other report is still waiting");
    await click(".db-whos-posting [role=alert] button");
    assert.dom("[role=alert]").doesNotExist("both reports recovered");
    assert.deepEqual(
      requests.slice(2),
      ["activity_by_category", "posters_by_member_type"],
      "each click reloads only its report"
    );
  });

  // parity: dashboard.engagement.filters.kept
  test("keeps all categories selected when refreshed data has saved filters", async function (assert) {
    const startDate = tracked(start);
    const data = tracked({
      ...engagement,
      posters: {},
      activity_by_category: {},
    });
    const requests = [];
    for (const report of ["activity_by_category", "posters_by_member_type"]) {
      pretender.get(`/admin/reports/${report}.json`, ({ queryParams }) => {
        requests.push([report, queryParams["filters[category_ids]"]]);
        return response({ report: { data: [], total: 0 } });
      });
    }
    await render(
      <template>
        <DashboardEngagement
          @endDate={{end}}
          @engagement={{data.value}}
          @startDate={{startDate.value}}
        />
      </template>
    );
    data.value = {
      ...engagement,
      posters: { category_ids: [1] },
      activity_by_category: { category_ids: [1] },
    };
    startDate.value = new Date(2026, 3, 2);
    await settled();
    assert.deepEqual(
      requests.sort(),
      [
        ["activity_by_category", undefined],
        ["posters_by_member_type", undefined],
      ],
      "both reports request all categories"
    );
  });

  test("shows every KPI with its formatted value", async function (assert) {
    await render(
      <template>
        <DashboardEngagement
          @endDate={{end}}
          @engagement={{engagement}}
          @startDate={{start}}
        />
      </template>
    );

    assert.dom(".db-section__metric").exists({ count: 3 });
    assert
      .dom(
        ".db-section__metrics .db-section__metric:nth-child(1) .db-section__metric-number"
      )
      .hasText("21.6%");
    assert
      .dom(
        ".db-section__metrics .db-section__metric:nth-child(2) .db-section__metric-number"
      )
      .hasText("150");
    assert
      .dom(
        ".db-section__metrics .db-section__metric:nth-child(3) .db-section__metric-number"
      )
      .hasText("248");
  });

  test("renders an inline error when the section fetch failed", async function (assert) {
    await render(
      <template>
        <DashboardEngagement
          @endDate={{end}}
          @engagement={{null}}
          @fetchError={{true}}
          @startDate={{start}}
        />
      </template>
    );

    assert.dom(".db-section__error").exists();
    assert.dom(".db-section__metric").doesNotExist();
  });

  test("omits the headline block when the engagement payload is missing", async function (assert) {
    await render(
      <template>
        <DashboardEngagement
          @endDate={{end}}
          @engagement={{null}}
          @startDate={{start}}
        />
      </template>
    );

    assert.dom(".db-section__subintro").doesNotExist();
  });

  test("shows new activity as an increase when the prior period has no activity", async function (assert) {
    const scenarioEngagement = {
      kpis: [
        {
          type: "new_signups",
          value: 10,
          previous_value: null,
          percent_change: null,
        },
      ],
    };

    await render(
      <template>
        <DashboardEngagement @engagement={{scenarioEngagement}} />
      </template>
    );

    assert
      .dom(".db-section__subintro")
      .hasText(
        "New signups have increased in the selected period New signups are up."
      );
  });

  test("shows the no-data message when no metric is measurable", async function (assert) {
    const scenarioEngagement = {
      kpis: [],
    };

    await render(
      <template>
        <DashboardEngagement @engagement={{scenarioEngagement}} />
      </template>
    );

    assert
      .dom(".db-section__subintro")
      .hasText(
        "Not enough activity yet to summarise engagement. Pick a longer date range or come back once your community has more activity."
      );
  });

  test("shows a decline when a negative half-step rounds to -0.1%", async function (assert) {
    const scenarioEngagement = {
      kpis: [
        {
          type: "dau_mau",
          value: 1999,
          previous_value: 2000,
          percent_change: -0.05,
        },
      ],
    };

    await render(
      <template>
        <DashboardEngagement @engagement={{scenarioEngagement}} />
      </template>
    );

    assert
      .dom(".db-section__subintro")
      .hasText(
        "Engagement has declined in the selected period Stickiness is down. Take a look at the activity by category to see which areas of your community may need your attention."
      );
  });

  test("recommends investigating disengaged members when daily engagement has the largest displayed decline", async function (assert) {
    const scenarioEngagement = {
      kpis: [
        {
          type: "dau_mau",
          value: 99.4,
          previous_value: 100,
          percent_change: -0.6,
        },
        {
          type: "daily_engaged_users",
          value: 98.6,
          previous_value: 100,
          percent_change: -1.4,
        },
        {
          type: "new_signups",
          value: 100,
          previous_value: 100,
          percent_change: 0,
        },
      ],
    };

    await render(
      <template>
        <DashboardEngagement @engagement={{scenarioEngagement}} />
      </template>
    );

    assert
      .dom(".db-section__subintro h3")
      .hasText("Some declines in engagement in the selected period");
    assert
      .dom(".db-section__subintro p")
      .hasText(
        "Stickiness and daily engagement are down, but new signups are holding steady. Investigate the decline to see which members have disengaged.",
        "recommends investigating disengaged members for the largest displayed decline"
      );
  });

  test("recommends reviewing activity by category when stickiness and daily engagement have equal displayed declines", async function (assert) {
    const scenarioEngagement = {
      kpis: [
        {
          type: "dau_mau",
          value: 89.6,
          previous_value: 100,
          percent_change: -10.4,
        },
        {
          type: "daily_engaged_users",
          value: 89.51,
          previous_value: 100,
          percent_change: -10.49,
        },
        {
          type: "new_signups",
          value: 100,
          previous_value: 100,
          percent_change: 0,
        },
      ],
    };

    await render(
      <template>
        <DashboardEngagement @engagement={{scenarioEngagement}} />
      </template>
    );

    assert
      .dom(".db-section__subintro p")
      .hasText(
        "Stickiness and daily engagement are down, but new signups are holding steady. Take a look at the activity by category to see which areas of your community may need your attention.",
        "recommends reviewing activity by category for equal displayed declines"
      );
  });

  test("summarizes measurable metrics when another metric is unavailable", async function (assert) {
    const scenarioEngagement = {
      kpis: [
        {
          type: "dau_mau",
          value: null,
          previous_value: null,
          percent_change: null,
        },
        {
          type: "daily_engaged_users",
          value: 120,
          previous_value: 100,
          percent_change: 20,
        },
        {
          type: "new_signups",
          value: 40,
          previous_value: 40,
          percent_change: 0,
        },
      ],
    };

    await render(
      <template>
        <DashboardEngagement @engagement={{scenarioEngagement}} />
      </template>
    );

    assert
      .dom(".db-section__subintro")
      .hasText(
        "Daily engagement has increased in the selected period Daily engagement is up, but new signups are flat."
      );
  });
});
