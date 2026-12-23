import { tracked } from "@glimmer/tracking";
import { click, find, render, settled, waitUntil } from "@ember/test-helpers";
import { module, test } from "qunit";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import selectKit from "discourse/tests/helpers/select-kit-helper";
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

  test("describes empty and completed queues without repeating the total", async function (assert) {
    const summary = tracked({ ...SUMMARY, total: 0, scanned: 0, counts: {} });
    await render(
      <template>
        <AiReviewScanSummary @initialSummary={{summary.value}} />
      </template>
    );

    assert
      .dom(".ai-scan-summary__status")
      .hasText(i18n("discourse_ai.review_scan.empty"));

    summary.value = { ...SUMMARY, total: 1, scanned: 1, counts: { spam: 1 } };
    await settled();
    assert
      .dom(".ai-scan-summary__status")
      .hasText(i18n("discourse_ai.review_scan.complete", { count: 1 }));
  });

  test("All clears only the outcome", async function (assert) {
    let route;
    this.owner.lookup("service:router").transitionTo = (...args) =>
      (route = args);
    await render(
      <template>
        <AiReviewScanSummary
          @additionalFilters={{hash ai_outcome="spam" source="test"}}
          @initialSummary={{SUMMARY}}
          @outcome="spam"
          @scoreType="8"
        />
      </template>
    );

    assert
      .dom('[data-outcome="all"]')
      .hasAttribute("aria-pressed", "false")
      .hasText(i18n("discourse_ai.review_scan.all"));
    await click('[data-outcome="all"]');
    assert.strictEqual(route[1].queryParams.score_type, "8");
    assert.deepEqual(JSON.parse(route[1].queryParams.additional_filters), {
      source: "test",
    });
  });

  test("filters by reason from the scan controls", async function (assert) {
    const summary = {
      ...SUMMARY,
      score_types: [
        ...SUMMARY.score_types,
        { id: "reason:fast_typer", name: "Fast typing" },
      ],
    };
    const patches = [];
    const onFilter = (patch) => patches.push(patch);
    await render(
      <template>
        <AiReviewScanSummary
          @initialSummary={{summary}}
          @onFilter={{onFilter}}
          @scoreType="8"
          @showReasonFilter={{true}}
        />
      </template>
    );

    const reason = selectKit(
      ".ai-scan-summary__controls .ai-scan-summary__reason"
    );
    await reason.expand();
    await reason.selectRowByValue("reason:fast_typer");
    assert.deepEqual(patches, [{ score_type: "reason:fast_typer" }]);
  });

  test("exposes the selected outcome and clears it without clearing the reason", async function (assert) {
    const patches = [];
    const onFilter = (patch) => patches.push(patch);
    await render(
      <template>
        <AiReviewScanSummary
          @initialSummary={{SUMMARY}}
          @onFilter={{onFilter}}
          @outcome="other"
          @scoreType="8"
          @showReasonFilter={{true}}
        />
      </template>
    );

    assert.dom(".ai-scan-summary__reason").includesText("Spam");
    assert
      .dom('[data-outcome="other"]')
      .hasAttribute(
        "aria-pressed",
        "true",
        "the active filter remains available at zero"
      );
    assert
      .dom('[data-outcome="spam"]')
      .hasAttribute("aria-pressed", "false", "other outcomes are unselected");
    await click('[data-outcome="other"]');
    assert.deepEqual(
      patches,
      [{ outcome: null }],
      "only the outcome is cleared"
    );
  });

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
    assert
      .dom(".ai-scan-summary h2")
      .hasText(i18n("discourse_ai.review_scan.title"));
    const instructions = i18n("discourse_ai.review_scan.instructions");
    assert
      .dom(".ai-scan-summary__instructions")
      .hasAttribute("aria-label", instructions)
      .hasAttribute("title", instructions);
    assert.dom(".ai-scan-summary__instructions .d-button-label").doesNotExist();
    assert.dom('[data-outcome="all"]').hasAttribute("aria-pressed", "true");
    assert
      .dom(".ai-scan-summary__status")
      .hasText(
        i18n("discourse_ai.review_scan.progress", { scanned: 3, count: 5 })
      );
    assert.dom(".ai-scan-summary progress").hasAttribute("value", "3");
    assert
      .dom(".ai-scan-summary__scan-btn")
      .hasAttribute(
        "aria-label",
        i18n("discourse_ai.review_scan.scan_remaining")
      );
    assert
      .dom('[data-outcome="not_spam"]')
      .hasText(i18n("discourse_ai.review_scan.count_not_spam", { count: 1 }));
    assert.dom('[data-outcome="other"]').doesNotExist();
    await click('[data-outcome="not_spam"]');
    await click('[data-outcome="all"]');
    assert.deepEqual(patches, [{ outcome: "not_spam" }, { outcome: null }]);
    await click(".ai-scan-summary__scan-btn");
    assert.strictEqual(op, "start");
    await waitUntil(() => !find(".ai-scan-summary progress"));
    assert.strictEqual(fetches, 2, "polls until scan completes");
    assert
      .dom(".ai-scan-summary__status")
      .hasText(i18n("discourse_ai.review_scan.complete", { count: 5 }));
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
          @showReasonFilter={{true}}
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
    assert
      .dom(".ai-scan-summary__reason")
      .doesNotExist("the review index provides its own reason picker");
    await click('[data-outcome="spam"]');
    assert.strictEqual(route[0], "review.index");
    assert.strictEqual(route[1].queryParams.score_type, "9");
    assert.strictEqual(
      route[1].queryParams.additional_filters,
      '{"ai_outcome":"spam"}'
    );
  });
});
