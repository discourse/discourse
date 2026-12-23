import { tracked } from "@glimmer/tracking";
import {
  click,
  render,
  settled,
  waitFor,
  waitUntil,
} from "@ember/test-helpers";
import { module, test } from "qunit";
import DashboardTraffic from "discourse/admin/components/dashboard/traffic";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";

const startDate = new Date(2026, 4, 1);
const endDate = new Date(2026, 4, 14);
const cardsPath = "/admin/dashboard/sections/traffic/cards.json";
const traffic = {
  kpis: { browser_pageviews: { value: 420 } },
  pageview_series: [],
  cards: [
    { id: "top_referrers", report: "top_referrers_by_browser_pageviews" },
    { id: "top_entry_urls", report: "top_entry_urls" },
    { id: "top_countries", report: "top_countries_by_browser_pageviews" },
  ],
};
const entryUrlCard = '[data-card-id="top_entry_urls"]';

module("Integration | Component | Dashboard | Traffic", function (hooks) {
  setupRenderingTest(hooks, { stubRouter: true });

  // parity: dashboard.traffic.cards.refresh
  test("keeps the last ranking visible until the latest date range resolves", async function (assert) {
    const date = tracked(startDate);
    const requestedDates = [];
    let finish;
    pretender.get(cardsPath, (request) => {
      const day = request.queryParams.start_date;
      requestedDates.push(day);
      if (day === "2026-05-05") {
        return new Promise((resolve) => {
          finish = resolve;
        });
      }
      return response({
        top_referrers: { rows: [] },
        top_countries: { rows: [] },
        top_entry_urls: {
          rows: [{ entry_url: `/${day}`, percent: 70, count: 15 }],
        },
      });
    });

    await render(
      <template>
        <DashboardTraffic
          @endDate={{endDate}}
          @startDate={{date.value}}
          @traffic={{traffic}}
        />
      </template>
    );
    date.value = new Date(2026, 4, 1);
    await settled();
    date.value = new Date(2026, 4, 5);
    await waitUntil(() => Boolean(finish));
    assert.dom(entryUrlCard + " .spinner").exists("the ranking is refreshing");
    assert
      .dom(".db-traffic__link")
      .hasText("/2026-05-01", "previous rows stay visible");

    date.value = new Date(2026, 4, 8);
    await waitFor(entryUrlCard + '[aria-busy="false"]');
    finish(response({ top_entry_urls: { rows: [] } }));
    await settled();
    assert
      .dom(".db-traffic__link")
      .hasText("/2026-05-08", "the obsolete response is ignored");
    assert.deepEqual(
      requestedDates,
      ["2026-05-01", "2026-05-05", "2026-05-08"],
      "each new date range requests all three rankings once"
    );
    assert.dom(entryUrlCard + " .spinner").doesNotExist("the ranking is ready");
  });

  // parity: dashboard.traffic.cards.retry
  test("shows successful cards alongside a retryable report error", async function (assert) {
    let attempts = 0;
    pretender.get(cardsPath, () => {
      attempts++;
      return response({
        top_referrers: { rows: [] },
        top_countries: { rows: [] },
        top_entry_urls:
          attempts === 1
            ? { rows: [], error: "timeout" }
            : { rows: [{ entry_url: "/latest", percent: 42, count: 100 }] },
      });
    });
    await render(
      <template>
        <DashboardTraffic
          @endDate={{endDate}}
          @startDate={{startDate}}
          @traffic={{traffic}}
        />
      </template>
    );
    assert
      .dom(entryUrlCard + " .db-skeleton.--error [role='alert'] p")
      .hasText(
        "Couldn't load top entry URLs.",
        "only the failed report shows an error"
      );
    assert
      .dom(".db-traffic__list-empty")
      .exists({ count: 2 }, "the other reports render");
    await click(entryUrlCard + " button");
    assert
      .dom(entryUrlCard + " .db-traffic__link")
      .hasText("/latest", "the failed ranking recovers");
    assert.strictEqual(attempts, 2, "retry sends one more batch");
  });
});
