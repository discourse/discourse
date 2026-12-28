import { tracked } from "@glimmer/tracking";
import { click, findAll, render, settled } from "@ember/test-helpers";
import { module, test } from "qunit";
import ReviewableBundledAction from "discourse/components/reviewable-bundled-action";
import DialogHolder from "discourse/dialog-holder/components/dialog-holder";
import DMenus from "discourse/float-kit/components/d-menus";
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
import AiReviewHeader from "discourse/plugins/discourse-ai/discourse/connectors/reviewable-item-summary/ai-review-header";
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

const why = ".ai-review-assessment__why";
const explanation = ".ai-review-assessment__explanation";
const details = ".ai-review-assessment__details";
const scores = ".ai-review-assessment__scores";

module("Integration | Component | AiReviewBulk", function (hooks) {
  setupRenderingTest(hooks, { stubRouter: true });

  test("inline outcomes, stale version, markers, and resolved hiding", async function (assert) {
    assert.strictEqual(formatConfidence(0.8996), "89.9%");
    this.currentUser.set("admin", true);
    const router = this.owner.lookup("service:router");
    router.currentRouteName = "review.index";
    let submitted;
    const perform = (_action, { actionParams }) => (submitted = actionParams);
    const approve = { action_name: "approve_post", label: "Approve post" };
    const assessment = {
      version: 0,
      outcome: "not_spam",
      confidence: 0.978,
      lifts_silence: true,
      action_name: approve.action_name,
      suggestion_id: 42,
      label: "Approve post",
    };
    const rev = tracked({
      status: PENDING,
      version: 0,
      ai_assessment: assessment,
      bundled_actions: [{ actions: [approve] }],
    });
    await render(
      <template>
        <DMenus />
        <AiReviewHeader @outletArgs={{hash reviewable=rev.value}} />
        <AiSuggestedAction
          @outletArgs={{hash performAction=perform reviewable=rev.value}}
        />
      </template>
    );
    assert
      .dom(explanation)
      .hasText("AI found no concern that needs attention.");
    assert.dom(why).hasText("Details");
    assert
      .dom(".ai-review-header .ai-review-assessment__badge")
      .hasText("Not spam");
    assert.dom(".ai-review-assessment").exists({ count: 1 });
    assert.dom(".ai-review-assessment__effect").doesNotExist();
    assert.dom(details).doesNotExist();
    await click(why);
    assert.dom(scores).hasText("Not spam 97.8%");
    assert
      .dom(details)
      .doesNotIncludeText("AI found no concern that needs attention.");
    await click(why);
    assert.dom(details).doesNotExist();
    assert
      .dom("button.ai-suggested-action.btn-success")
      .hasText("Approve and unsilence")
      .hasAttribute("aria-label", "Apply AI suggestion: Approve and unsilence");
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
    assert.dom(explanation).hasText("AI hasn’t scanned this item yet.");
    assert.dom(why).doesNotExist();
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
    assert.dom(".ai-review-assessment__badge").hasText("Likely spam");
    await click(why);
    assert
      .dom(explanation)
      .hasText(
        "AI is confident in its verdict but unsure what action to take."
      );
    assert.dom(scores).hasText("Spam 98.2% Action 64%");
    assert.dom(".ai-review-assessment__instructions").doesNotExist();
    assert.dom("button.ai-suggested-action").doesNotExist();

    router.currentRouteName = "review.show";
    await settled();
    assert.dom(".ai-review-assessment__instructions").exists();

    const refusal = { version: 1, outcome: "uncertain", detail: "refused" };
    rev.value = { ...rev.value, ai_assessment: refusal };
    await settled();
    assert.dom(explanation).hasText("AI couldn’t reach a conclusion.");
    assert.dom(scores).doesNotExist();

    rev.value = { status: APPROVED, version: 0, ai_assessment: assessment };
    await settled();
    assert.dom(".ai-review-header").doesNotExist();
  });

  test("matches the suggestion button and verdict across review reasons", async function (assert) {
    const reviewable = tracked({ version: 1, status: PENDING });
    const perform = () => assert.step("performed");
    await render(
      <template>
        <AiReviewHeader @outletArgs={{hash reviewable=reviewable.value}} />
        <AiSuggestedAction
          @outletArgs={{hash performAction=perform reviewable=reviewable.value}}
        />
      </template>
    );

    for (const [outcome, verdict, actionName, style, button] of [
      ["not_spam", "not_spam", "approve_post", "--clear", "btn-success"],
      ["other", "no_issue", "approve_post", "--clear", "btn-success"],
      ["other", "appropriate", "post-disagree", "--clear", "btn-success"],
      ["other", "on_topic", "post-disagree", "--clear", "btn-success"],
      ["spam", "spam", "reject_post", "--issue", "btn-danger"],
      ["other", "issue", "revise_and_reject_post", "--issue", "btn-danger"],
      [
        "other",
        "inappropriate",
        "post-agree_and_edit",
        "--issue",
        "btn-danger",
      ],
      ["other", "off_topic", "post-agree_and_keep", "--issue", "btn-danger"],
      ["other", null, "approve_post", "--other", "btn-primary"],
    ]) {
      reviewable.value = {
        ...reviewable.value,
        bundled_actions: [{ actions: [{ action_name: actionName }] }],
        ai_assessment: {
          version: 1,
          suggestion_id: 88,
          outcome,
          verdict,
          action_name: actionName,
          label: actionName,
        },
      };
      await settled();
      assert.dom(".ai-review-header").hasClass(style, verdict);
      assert.dom(".ai-suggested-action").hasClass(button, verdict);
    }
    assert.verifySteps([]);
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
        <DMenus />
        <AiReviewAssessment @assessment={{assessment.value}} />
      </template>
    );
    assert.dom(".ai-review-assessment__badge").hasText("Likely inappropriate");
    assert.dom(".ai-review-assessment").hasClass("--issue");
    assert.dom(why).hasText("Details");
    assert.dom(scores).doesNotExist();
    await click(why);
    assert.dom(scores).hasText("Inappropriate 93.2% Edit post 60.7%");

    assessment.value = {
      outcome: "other",
      verdict: "issue",
      confidence: 0.934,
      label: "Request revision",
      action_confidence: 0.91,
    };
    await settled();
    assert
      .dom(".ai-review-assessment.--issue .ai-review-assessment__badge")
      .hasText("Issue detected");
    assert.dom(".ai-review-assessment .d-icon-triangle-exclamation").exists();

    assessment.value = {
      outcome: "other",
      verdict: "no_issue",
      confidence: 0.986,
      label: "Approve post",
      action_confidence: 0.977,
    };
    await settled();
    assert.dom(".ai-review-assessment__badge").hasText("No issue detected");
    assert
      .dom(".ai-review-assessment .d-icon-triangle-exclamation")
      .doesNotExist();
    assert.dom(scores).hasText("No issue detected 98.6% Approve post 97.7%");
    assert.dom(explanation).hasText("AI is confident about this result.");

    assessment.value = {
      outcome: "other",
      label: "Approve post",
      confidence: 0.94,
    };
    await settled();
    assert.dom(scores).hasText("Approve post 94%");

    assessment.value = {
      outcome: "not_spam",
      action_name: "post-disagree",
      confidence: 0.97,
      lifts_silence: true,
    };
    await settled();
    assert
      .dom(".ai-review-assessment__effect")
      .hasText("Lifts automatic silence");

    assessment.value = {
      outcome: "uncertain",
      verdict: "off_topic",
      confidence: 0.72,
      action_confidence: 0.4,
      detail: "weak_verdict",
    };
    await settled();
    assert.dom(".ai-review-assessment__badge").hasText("Uncertain");
    assert.dom(".ai-review-assessment").hasClass("--uncertain");
    assert.dom(scores).hasText("Off-topic 72% Action 40%");
    assert
      .dom(explanation)
      .includesText("AI wasn’t confident enough to suggest an action.");

    assessment.value = {
      outcome: "uncertain",
      verdict: "not_spam",
      confidence: 0.85,
      detail: "conflict",
    };
    await settled();
    assert.dom(".ai-review-assessment").hasClass("--uncertain");
    assert.dom(scores).hasText("Not spam 85%");
    assert
      .dom(explanation)
      .includesText("AI’s verdict and recommended action disagree.");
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
      mk(
        1,
        "alice",
        { ...clear, action_name: "approve_post", lifts_silence: true },
        ok
      ),
      mk(2, "alice", spam, blk),
      mk(3, "bob", { outcome: "waiting" }, null),
      mk(5, "drew", { outcome: "other", confidence: 0.95 }, ok),
      mk(
        6,
        "riley",
        {
          outcome: "uncertain",
          detail: "weak_verdict",
          verdict: "spam",
          confidence: 0.72,
          action_confidence: 0.4,
          custom_instructions_used: true,
        },
        null
      ),
      mk(4, "carol", clear, ok, "private"),
      mk(
        7,
        "casey",
        spam,
        { label: "Edit post", server_action: "edit_post" },
        "needs_input"
      ),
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
    assert
      .dom(".ai-review-bulk__eligible-only")
      .hasAttribute("role", "switch")
      .hasAttribute("aria-checked", "false");
    assert.dom(".ai-review-bulk__eligible-label").hasText("Eligible only");
    assert.dom(r(1, "checkbox")).isNotChecked();
    assert.dom(r(3, "checkbox")).isDisabled();
    assert.dom(r(4, "open")).hasText("Private content");
    assert.dom(r(4, "action-label")).hasText("Approve");
    assert.dom(r(7, "checkbox")).isDisabled();
    assert
      .dom(r(7, "open"))
      .hasText("Edit post")
      .hasAttribute("href", "/review/7");
    assert.dom(`${r(7, "open")} .d-icon-up-right-from-square`).exists();
    assert.dom(r(7, "status")).hasNoText();
    assert.dom(r(1, "action-label")).hasText("Approve and unsilence");
    assert
      .dom("[data-reviewable-id='1'] .ai-review-assessment__effect")
      .doesNotExist();
    assert.dom(r(5, "action-label")).hasText("Approve");
    assert.dom(why).doesNotExist();
    assert
      .dom("th.ai-review-bulk__confidence[scope='col']")
      .hasText("AI confidence");
    assert.dom(r(2, "assessment")).includesText("Spam").doesNotIncludeText("%");
    assert.dom(r(2, "action-label")).hasText("Block");
    assert.dom(`${r(2, "score")} dt`).exists({ count: 2 });
    assert
      .dom(`${r(2, "score")}:first-child dt`)
      .hasText("Spam")
      .doesNotHaveClass("sr-only");
    assert.dom(`${r(2, "score")}:first-child dd`).hasText("99%");
    assert
      .dom(`${r(2, "score")}:last-child dt`)
      .hasText("Block")
      .doesNotHaveClass("sr-only");
    assert.dom(`${r(2, "score")}:last-child dd`).hasText("94%");
    assert.dom(r(2, "item")).includesText("alice").includesText("Fast typing");
    assert.dom(`${r(2, "assessment")} ${explanation}`).doesNotExist();
    assert.dom(r(2, "open")).doesNotExist();
    assert.dom(r(5, "confidence")).hasText("Approve 95%");
    assert.dom(r(6, "confidence")).hasText("Spam 72% Action 40%");
    assert
      .dom(r(6, "assessment"))
      .includesText("AI used custom instructions for this scan.");
    assert.dom(r(3, "confidence")).hasNoText();
    assert.dom(r(6, "action-label")).doesNotExist();
    assert
      .dom(r(3, "assessment"))
      .includesText("AI hasn’t scanned this item yet.");
    assert.dom(r(2, "checkbox")).isNotChecked();
    assert
      .dom("[data-reviewable-id='5'] .ai-review-assessment__badge")
      .hasText("Other action");

    const selectAll = ".ai-review-bulk__select-all";
    const label = ".ai-review-bulk__select-all-label";
    assert.dom(selectAll).isNotChecked();
    assert.dom(label).hasText("Select eligible on this page");
    await click(selectAll);
    assert.dom(selectAll).isChecked();
    assert.dom(label).hasText("Select eligible on this page");
    await click(label);
    assert.dom(selectAll).isNotChecked();
    assert.dom(".ai-review-bulk__row input:checked").doesNotExist();
    await click(selectAll);
    assert.dom(".ai-review-bulk__conflict").includesText("alice");
    assert.dom(".ai-review-bulk__apply").isDisabled();

    await click(r(1, "checkbox"));
    assert.dom(selectAll).isNotChecked();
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
        <DMenus />
        <AiReviewHeader @outletArgs={{hash reviewable=reviewable}} />
        <AiSuggestedAction
          @outletArgs={{hash performAction=perform reviewable=reviewable}}
        />
        <ReviewableBundledAction
          @bundle={{bundle}}
          @performAction={{perform}}
        />
      </template>
    );

    assert.dom(".ai-review-assessment__badge").hasText("Likely spam");
    await click(why);
    assert.dom(scores).hasText("Spam 86.2% Delete post 54.5%");
    await click(why);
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
