import { tracked } from "@glimmer/tracking";
import { click, find, render, settled, waitUntil } from "@ember/test-helpers";
import { module, test } from "qunit";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import dSelect from "discourse/tests/helpers/ui-kit/select/d-select-helper";
import { i18n } from "discourse-i18n";
import AiReviewScanSummary from "discourse/plugins/discourse-ai/discourse/components/ai-review-scan-summary";

const SUMMARY = {
  total: 5,
  scanned: 3,
  counts: { spam: 1, not_spam: 1, other: 0, uncertain: 1, waiting: 2 },
  paused: true,
  blocker: null,
  score_types: [{ id: 8, name: "Spam" }],
};

module("Integration | Component | AiReviewScanSummary", function (hooks) {
  setupRenderingTest(hooks);

  test("seeds, filters, scans, polls, refreshes, and shows blockers", async function (assert) {
    const patches = [];
    let op;
    let fetches = 0;
    pretender.post("/review/bulk/scan.json", (req) => {
      op = new URLSearchParams(req.requestBody).get("operation");
      return response(204, {});
    });
    pretender.get("/review/bulk/summary.json", () => {
      const other = fetches++ ? 2 : 1;
      return response({
        ...SUMMARY,
        scanned: SUMMARY.scanned + other,
        counts: {
          ...SUMMARY.counts,
          other,
          waiting: SUMMARY.counts.waiting - other,
        },
        paused: false,
        scanning: other < 2,
      });
    });
    this.currentUser.set("admin", true);
    const seed = tracked(SUMMARY);
    const refreshKey = tracked(0);
    const onFilter = (p) => patches.push(p);
    await render(
      <template>
        <AiReviewScanSummary
          @initialSummary={{seed.value}}
          @onFilter={{onFilter}}
          @pollIntervalMs={{10}}
          @refreshKey={{refreshKey.value}}
          @scoreType="8"
        />
      </template>
    );
    assert.strictEqual(fetches, 0, "seeds without fetching");
    assert.dom(".ai-scan-summary__total").includesText("3 of 5");
    assert.dom(".ai-scan-summary__filters.--scoped").exists();
    assert.dom('[data-outcome="other"]').doesNotExist();
    await click('[data-outcome="not_spam"]');
    await click(".ai-scan-summary__total");
    assert.deepEqual(patches, [
      { outcome: "not_spam" },
      { outcome: null, score_type: null },
    ]);
    await click(".ai-scan-summary__scan-btn");
    assert.strictEqual(op, "start");
    await waitUntil(() =>
      find(".ai-scan-summary__total")?.textContent?.includes("5 of 5")
    );
    assert.strictEqual(fetches, 2, "polls until scan completes");
    assert.dom('[data-outcome="other"]').hasText("2 other actions");
    refreshKey.value++;
    await settled();
    assert.strictEqual(fetches, 3, "refreshKey triggers refresh");
    seed.value = {
      ...SUMMARY,
      counts: { ...SUMMARY.counts, spam: 0, other: 1 },
      blocker: "no_credits",
    };
    await settled();
    assert.strictEqual(fetches, 3, "adopts new seed without fetching");
    assert.dom('[data-outcome="other"]').hasText("1 other action");
    assert.dom(".ai-scan-summary__blocker").exists();
    assert.dom(".ai-scan-summary__scan-btn").doesNotExist();
  });

  test("filters by reason with the new select controls", async function (assert) {
    this.siteSettings.enable_new_select_controls = true;
    const patches = [];
    const onFilter = (patch) => patches.push(patch);
    const summary = {
      ...SUMMARY,
      score_types: [...SUMMARY.score_types, { id: 9, name: "Off-topic" }],
    };
    await render(
      <template>
        <AiReviewScanSummary
          @initialSummary={{summary}}
          @onFilter={{onFilter}}
          @scoreType="8"
        />
      </template>
    );
    const reason = ".ai-scan-summary__reason";

    assert.dSelect(reason).hasLabel("Spam");
    assert.strictEqual(
      dSelect(reason).accessibleName(),
      i18n("review.filters.score_type.title")
    );

    await dSelect(reason).open();
    assert.dSelect(reason).hasNoneOption(i18n("review.filters.score_type.all"));

    await dSelect(reason).select(9);
    await dSelect(reason).selectNone();

    assert.deepEqual(patches, [{ score_type: "9" }, { score_type: null }]);
  });

  test("loads unseeded, ignores stale responses, and routes", async function (assert) {
    const gates = [Promise.withResolvers(), Promise.withResolvers()];
    const queries = [];
    let route;
    this.owner.lookup("service:router").transitionTo = (...a) => (route = a);
    pretender.get("/review/bulk/summary.json", async (req) => {
      const i = queries.push(req.queryParams.score_type) - 1;
      await gates[i].promise;
      return response({ ...SUMMARY, scanned: i ? 4 : 1 });
    });
    const scoreType = tracked("8");
    const done = render(
      <template>
        <AiReviewScanSummary @scoreType={{scoreType.value}} />
      </template>
    );
    await waitUntil(() => queries.length === 1);
    scoreType.value = "9";
    await waitUntil(() => queries.length === 2);
    gates[1].resolve();
    await waitUntil(() => find(".ai-scan-summary__total"));
    gates[0].resolve();
    await done;
    assert.dom(".ai-scan-summary__total").includesText("4 of 5");
    await click('[data-outcome="spam"]');
    assert.strictEqual(route[0], "review.index");
    assert.strictEqual(route[1].queryParams.score_type, "9");
    assert.strictEqual(
      route[1].queryParams.additional_filters,
      '{"ai_outcome":"spam"}'
    );
  });
});
