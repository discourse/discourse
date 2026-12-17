import { tracked } from "@glimmer/tracking";
import { click, findAll, render, settled } from "@ember/test-helpers";
import { module, test } from "qunit";
import ReviewableBundledAction from "discourse/components/reviewable-bundled-action";
import DialogHolder from "discourse/dialog-holder/components/dialog-holder";
import { applyValueTransformer } from "discourse/lib/transformer";
import { APPROVED, PENDING } from "discourse/models/reviewable";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, {
  parsePostData,
  response,
} from "discourse/tests/helpers/create-pretender";
import selectKit from "discourse/tests/helpers/select-kit-helper";
import AiReviewAssessment, {
  formatConfidence,
} from "discourse/plugins/discourse-ai/discourse/components/ai-review-assessment";
import AiReviewBulk from "discourse/plugins/discourse-ai/discourse/components/ai-review-bulk";
import AiSuggestedAction from "discourse/plugins/discourse-ai/discourse/connectors/reviewable-before-actions/ai-suggested-action";
import aiReviewableStatus from "discourse/plugins/discourse-ai/discourse/initializers/ai-reviewable-status";

const mk = (id, username, assessment, action, blocked_reason) => ({
  id,
  suggestion_id: action ? 100 + id : null,
  type: "ReviewableQueuedPost",
  version: 0,
  created_at: "2026-12-14T00:00:00Z",
  username,
  reasons: ["Fast typing"],
  assessment,
  action,
  blocked_reason,
});
const r = (id, cls) => `[data-reviewable-id='${id}'] .ai-review-bulk__${cls}`;

module("Integration | Component | AiReviewBulk", function (hooks) {
  setupRenderingTest(hooks);

  test("inline outcomes, stale version, markers, and resolved hiding", async function (assert) {
    assert.strictEqual(formatConfidence(0.8996), "89.9%");
    this.currentUser.set("admin", true);
    let submitted;
    const perform = (_action, { actionParams }) => (submitted = actionParams);
    const approve = { action_name: "user-approve_user", label: "No" };
    const assessment = {
      version: 0,
      outcome: "not_spam",
      confidence: 0.978,
      lifts_silence: true,
      action_name: approve.action_name,
      suggestion_id: 42,
      label: "Approve user",
    };
    const rev = tracked({
      status: PENDING,
      version: 0,
      ai_assessment: assessment,
      bundled_actions: [{ actions: [approve] }],
    });
    await render(
      <template>
        <AiSuggestedAction
          @outletArgs={{hash performAction=perform reviewable=rev.value}}
        />
      </template>
    );
    assert.dom(".ai-review-assessment__badge").hasText("Not spam");
    assert
      .dom(".ai-review-assessment__meta")
      .hasText("97.8% · Lifts automatic silence");
    assert
      .dom("button.ai-suggested-action.btn-primary")
      .hasText("Approve user");
    await click("button.ai-suggested-action");
    assert.deepEqual(submitted, {
      ai_inline_suggestion_id: 42,
      ai_lifts_silence: true,
    });
    assert
      .dom("button.ai-suggested-action")
      .doesNotExist(
        "an attempt that leaves the item pending yields the button"
      );

    rev.value = { ...rev.value, version: 1 };
    await settled();
    assert.dom(".ai-review-assessment__badge").hasText("Waiting");
    assert.dom(".ai-review-assessment__meta").hasText("Not scanned yet");
    assert.dom("button.ai-suggested-action").doesNotExist();
    rev.value = {
      ...rev.value,
      ai_assessment: {
        version: 1,
        outcome: "uncertain",
        verdict: "spam",
        confidence: 0.982,
        action_confidence: 0.64,
        detail: "action_uncertain",
      },
    };
    await settled();
    assert.dom(".ai-review-assessment__badge").hasText("Likely spam · 98.2%");
    assert.dom(".ai-review-assessment__meta").hasText("Action uncertain · 64%");
    assert.dom(".ai-review-assessment__instructions").exists();
    assert.dom("button.ai-suggested-action").doesNotExist();

    const refusal = { version: 1, outcome: "uncertain", detail: "refused" };
    rev.value = { ...rev.value, ai_assessment: refusal };
    await settled();
    assert.dom(".ai-review-assessment__meta").hasText("No conclusion");

    rev.value = { status: APPROVED, version: 0, ai_assessment: assessment };
    await settled();
    assert.dom(".ai-review-assessment").doesNotExist();
  });

  test("shows the reported issue independently of the action confidence", async function (assert) {
    const assessment = tracked({
      outcome: "uncertain",
      verdict: "inappropriate",
      confidence: 0.932,
      action_confidence: 0.607,
      detail: "action_uncertain",
      ranked_action_label: "Edit post",
    });
    await render(
      <template>
        <AiReviewAssessment @assessment={{assessment.value}} />
      </template>
    );
    assert
      .dom(".ai-review-assessment__badge")
      .hasText("Likely inappropriate · 93.2%");
    assert.dom(".ai-review-assessment__meta").hasText("Edit post: 60.7%");

    assessment.value = {
      outcome: "other",
      verdict: "on_topic",
      confidence: 0.92,
      action_confidence: 0.75,
    };
    await settled();
    assert.dom(".ai-review-assessment__badge").hasText("On-topic");
    assert.dom(".ai-review-assessment__meta").hasText("92% · Action 75%");

    assessment.value = {
      outcome: "uncertain",
      verdict: "off_topic",
      confidence: 0.72,
      detail: "weak_verdict",
    };
    await settled();
    assert.dom(".ai-review-assessment__badge").hasText("Uncertain");
    assert
      .dom(".ai-review-assessment__meta")
      .hasText("Off-topic 72% · Below threshold");
  });

  test("bulk defaults, conflicts, confirm, PUT marker, and state retention", async function (assert) {
    const ok = { label: "Approve", server_action: "approve_post" };
    const blk = {
      label: "Block",
      server_action: "delete_user_block",
      destructive: true,
    };
    const clear = { outcome: "not_spam", confidence: 0.97 };
    const spam = { outcome: "spam", confidence: 0.99, action_confidence: 0.94 };
    const rows = tracked([
      mk(1, "alice", { ...clear, lifts_silence: true }, ok),
      mk(2, "alice", spam, blk),
      mk(3, "bob", { outcome: "waiting" }, null),
      mk(5, "drew", { outcome: "other" }, ok),
      mk(4, "carol", clear, ok, "private"),
    ]);
    let applied = 0;
    const onApplied = () => {
      applied++;
      rows.value = [...rows.value];
    };
    const requests = [];
    pretender.put("/review/:id/perform/:action", (req) => {
      requests.push([
        req.params.id,
        parsePostData(req.requestBody).ai_suggestion_id,
      ]);
      return requests.length === 1
        ? response(422, { errors: ["Conflict"] })
        : response({ reviewable_perform_result: {} });
    });

    await render(
      <template>
        <AiReviewBulk @onApplied={{onApplied}} @suggestions={{rows.value}} />
        <DialogHolder />
      </template>
    );
    assert.dom(r(1, "checkbox")).isNotChecked();
    assert.dom(r(3, "checkbox")).isDisabled();
    assert.dom(r(4, "open")).exists();
    assert
      .dom("[data-reviewable-id='1'] .ai-review-assessment__meta")
      .hasText("97% · Lifts automatic silence");
    assert
      .dom("[data-reviewable-id='2'] .ai-review-assessment__meta")
      .hasText("99% · Action 94%");
    assert
      .dom("[data-reviewable-id='5'] .ai-review-assessment__badge")
      .hasText("Other action");

    await click(".ai-review-bulk__select-all");
    assert.dom(".ai-review-bulk__conflict").includesText("alice");
    assert.dom(".ai-review-bulk__apply").isDisabled();

    await click(r(1, "checkbox"));
    await click(".ai-review-bulk__apply");
    assert.dom(".dialog-body").includesText("Block (1)").includesText("IP");
    await click(".dialog-footer .btn-danger");
    assert.strictEqual(applied, 1);
    assert.dom(r(2, "status")).includesText("Conflict");
    assert.dom(r(5, "status")).includesText("Applied");
    assert.dom(r(5, "checkbox")).isDisabled();
    await click(r(2, "checkbox"));
    await click(".ai-review-bulk__apply");
    await click(".dialog-footer .btn-danger");
    assert.deepEqual(requests, [
      ["2", "102"],
      ["5", "105"],
      ["2", "102"],
    ]);
  });

  test("ranks the manual dropdown without enabling an AI action", async function (assert) {
    aiReviewableStatus.initialize(this.owner);
    const actions = ["hide", "delete", "keep", "edit"].map((action_name) => ({
      action_name,
      label: action_name,
    }));
    const reviewable = {
      status: PENDING,
      version: 0,
      bundled_actions: [{ label: "Yes", actions }],
      ai_assessment: {
        version: 0,
        outcome: "uncertain",
        detail: "action_uncertain",
        verdict: "spam",
        confidence: 0.862,
        action_confidence: 0.545,
        ranked_action_label: "Delete post",
        action_probabilities: { hide: 0.32, delete: 0.545, keep: 0 },
      },
    };
    const [bundle] = applyValueTransformer(
      "reviewable-primary-bundles",
      reviewable.bundled_actions,
      { reviewable }
    );
    let performed;
    const perform = (action) => (performed = action);

    await render(
      <template>
        <AiSuggestedAction
          @outletArgs={{hash performAction=perform reviewable=reviewable}}
        />
        <ReviewableBundledAction
          @bundle={{bundle}}
          @performAction={{perform}}
        />
      </template>
    );

    assert.dom(".ai-review-assessment__badge").hasText("Likely spam · 86.2%");
    assert.dom(".ai-review-assessment__meta").hasText("Delete post: 54.5%");
    assert.dom("button.ai-suggested-action").doesNotExist();

    const dropdown = selectKit(".reviewable-action-dropdown.hide");
    await dropdown.expand();
    const rows = findAll(".reviewable-action-dropdown .select-kit-row");
    assert.dom(rows[0]).hasText("delete 54.5%");
    assert.dom(rows[1]).hasText("hide 32.0%");
    assert.dom(rows[2]).hasText("keep 0.0%");
    assert.dom(rows[3]).hasText("edit");
    await dropdown.selectRowByValue("delete");
    assert.strictEqual(performed, actions[1]);
  });
});
