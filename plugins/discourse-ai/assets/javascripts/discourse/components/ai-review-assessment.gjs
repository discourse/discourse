import Component from "@glimmer/component";
import { trackedSet } from "@ember/reactive/collections";
import { service } from "@ember/service";
import DMenu from "discourse/float-kit/components/d-menu";
import getURL from "discourse/lib/get-url";
import { PENDING } from "discourse/models/reviewable";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import { i18n } from "discourse-i18n";

export const instructionsUrl = getURL(
  "/admin/plugins/discourse-ai/ai-features/15/edit"
);
const PREFIX = "discourse_ai.review_assessment";
export const OUTCOME_ICONS = {
  not_spam: "circle-check",
  spam: "triangle-exclamation",
  other: "discourse-sparkles",
  uncertain: "circle-question",
  waiting: "clock",
};
const WAITING = { outcome: "waiting" };

// The “Other actions” filter includes both clear verdicts and detected issues.
export function assessmentStyle({ outcome, detail, verdict }) {
  if (
    outcome === "waiting" ||
    (outcome === "uncertain" && detail !== "action_uncertain")
  ) {
    return { mod: `--${outcome}`, icon: OUTCOME_ICONS[outcome] };
  }

  const result = verdict || outcome;
  if (["not_spam", "no_issue", "appropriate", "on_topic"].includes(result)) {
    return {
      mod: "--clear",
      icon: OUTCOME_ICONS.not_spam,
      buttonClass: "btn-success",
    };
  }
  if (["spam", "issue", "inappropriate", "off_topic"].includes(result)) {
    return {
      mod: "--issue",
      icon: OUTCOME_ICONS.spam,
      buttonClass: "btn-danger",
    };
  }
  return {
    mod: "--other",
    icon: OUTCOME_ICONS.other,
    buttonClass: "btn-primary",
  };
}

// A new flag drops the suggestion server-side without changing the version this page holds.
const attemptedSuggestionIds = trackedSet();

export function markAiSuggestionAttempted(suggestionId) {
  attemptedSuggestionIds.add(suggestionId);
}

export function resetAttemptedSuggestionIds() {
  attemptedSuggestionIds.clear();
}

export function formatConfidence(v, fixed = false) {
  if (typeof v !== "number" || Number.isNaN(v)) {
    return null;
  }
  const percent = Math.floor(Math.min(1, Math.max(0, v)) * 1000 + 1e-9) / 10;
  return `${fixed ? percent.toFixed(1) : percent}%`;
}

// Older action-only scans use confidence for the action.
function isActionOnly({ outcome, detail, verdict }) {
  return !verdict && (outcome === "other" || detail === "weak_action");
}

function actionConfidence(assessment) {
  return formatConfidence(
    isActionOnly(assessment)
      ? assessment.confidence
      : assessment.action_confidence,
    Boolean(assessment.ranked_action_label)
  );
}

function isQueuedApproval(assessment) {
  return ["approve_post", "approve_post_closed"].includes(
    assessment.action_name
  );
}

export function suggestedActionLabel(assessment, label = assessment.label) {
  return assessment.lifts_silence && isQueuedApproval(assessment)
    ? i18n(`${PREFIX}.approve_and_unsilence`)
    : label;
}

export function currentAiAssessment(reviewable) {
  const assessment = reviewable?.ai_assessment;
  if (!assessment || reviewable.status !== PENDING) {
    return {};
  }
  if (
    !Number.isInteger(assessment.version) ||
    assessment.version !== reviewable.version
  ) {
    return { assessment: WAITING };
  }
  if (
    !assessment.action_name ||
    !Number.isInteger(assessment.suggestion_id) ||
    attemptedSuggestionIds.has(assessment.suggestion_id)
  ) {
    return { assessment };
  }
  const action = reviewable.bundled_actions
    ?.flatMap((bundle) => bundle.actions)
    .find((candidate) => candidate.action_name === assessment.action_name);
  return { assessment, action, actionLabel: suggestedActionLabel(assessment) };
}

export function assessmentScores(assessment, actionLabel) {
  const { outcome, detail, verdict, confidence, label, ranked_action_label } =
    assessment;
  if (detail === "refused") {
    return [];
  }

  const scores = [];
  const detection = !isActionOnly(assessment) && formatConfidence(confidence);
  if (detection) {
    scores.push({
      label: i18n(`${PREFIX}.outcome_${verdict || outcome}`),
      percent: detection,
    });
  }

  const action = actionConfidence(assessment);
  if (action) {
    scores.push({
      label:
        ranked_action_label || actionLabel || label || i18n(`${PREFIX}.action`),
      percent: action,
    });
  }
  return scores;
}

export default class AiReviewAssessment extends Component {
  @service currentUser;

  get view() {
    const { outcome, detail, verdict } = this.args.assessment;
    const uncertain = outcome === "uncertain";
    const likely = detail === "action_uncertain" && verdict;
    const label = !uncertain && verdict ? verdict : outcome;

    return {
      ...assessmentStyle(this.args.assessment),
      label: likely
        ? i18n(`${PREFIX}.likely_${verdict}`)
        : i18n(`${PREFIX}.outcome_${label}`),
      showSilenceEffect:
        this.args.assessment.lifts_silence &&
        !isQueuedApproval(this.args.assessment),
      canEdit:
        uncertain && this.args.showInstructionsLink && this.currentUser?.admin,
    };
  }

  get scores() {
    if (!this.args.inlineDetails) {
      return assessmentScores(this.args.assessment, this.args.actionLabel);
    }
  }

  get explanation() {
    const { outcome, detail, verdict } = this.args.assessment;
    if (detail || outcome === "waiting" || outcome === "not_spam") {
      return i18n(`${PREFIX}.details.${detail || outcome}`);
    }
    return i18n(
      `${PREFIX}.details.${!verdict && outcome === "other" ? "action_only" : "suggested"}`
    );
  }

  <template>
    {{#let this.view this.scores as |v scores|}}
      <div class="ai-review-assessment {{v.mod}}" ...attributes>
        <span class="ai-review-assessment__badge">{{dIcon v.icon}}
          {{v.label}}</span>
        {{#if
          (or
            (not @inlineDetails)
            @assessment.detail
            (eq @assessment.outcome "waiting")
          )
        }}
          <span
            class="ai-review-assessment__explanation"
          >{{this.explanation}}</span>
        {{/if}}
        {{#if @inlineDetails}}
          {{#if @assessment.custom_instructions_used}}
            <span>{{i18n
                "discourse_ai.review_assessment.custom_instructions"
              }}</span>
          {{/if}}
        {{else if
          (or scores.length @assessment.custom_instructions_used v.canEdit)
        }}
          <DMenu
            @ariaLabel={{i18n "discourse_ai.review_assessment.details_label"}}
            @arrow={{true}}
            @identifier="ai-review-explanation"
            @inlineTabOrder={{true}}
            @label={{i18n "discourse_ai.review_assessment.show_details"}}
            @maxWidth={{300}}
            @placement="bottom"
            @triggerClass="btn-link ai-review-assessment__why"
          >
            <div class="ai-review-assessment__details">
              {{#if scores.length}}
                <strong>{{i18n
                    "discourse_ai.review_assessment.confidence"
                  }}</strong>
                <dl class="ai-review-assessment__scores">
                  {{#each scores as |score|}}
                    <dt>{{score.label}}</dt>
                    <dd>{{score.percent}}</dd>
                  {{/each}}
                </dl>
              {{/if}}
              {{#if @assessment.custom_instructions_used}}
                <span>{{i18n
                    "discourse_ai.review_assessment.custom_instructions"
                  }}</span>
              {{/if}}
              {{#if v.canEdit}}
                <a
                  class="ai-review-assessment__instructions"
                  href={{instructionsUrl}}
                >{{i18n "discourse_ai.review_assessment.edit_instructions"}}</a>
              {{/if}}
            </div>
          </DMenu>
        {{/if}}
        {{#if v.showSilenceEffect}}
          <span class="ai-review-assessment__effect">{{i18n
              "discourse_ai.review_assessment.lifts_silence"
            }}</span>
        {{/if}}
      </div>
    {{/let}}
  </template>
}
