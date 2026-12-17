import Component from "@glimmer/component";
import { trackedSet } from "@ember/reactive/collections";
import { service } from "@ember/service";
import getURL from "discourse/lib/get-url";
import { PENDING } from "discourse/models/reviewable";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import { i18n } from "discourse-i18n";

export const instructionsUrl = getURL(
  "/admin/plugins/discourse-ai/ai-features/15/edit"
);
const PREFIX = "discourse_ai.review_assessment";
const ICONS = {
  not_spam: "circle-check",
  spam: "triangle-exclamation",
  other: "discourse-sparkles",
  uncertain: "circle-question",
  waiting: "clock",
};
const WAITING = { outcome: "waiting" };

// A new flag drops the suggestion server-side without changing the version this page holds.
const attemptedSuggestionIds = trackedSet();

export function markAiSuggestionAttempted(suggestionId) {
  attemptedSuggestionIds.add(suggestionId);
}

export function formatConfidence(v, fixed = false) {
  if (typeof v !== "number" || Number.isNaN(v)) {
    return null;
  }
  const percent = Math.floor(Math.min(1, Math.max(0, v)) * 1000 + 1e-9) / 10;
  return `${fixed ? percent.toFixed(1) : percent}%`;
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
  return { assessment, action };
}

export default class AiReviewAssessment extends Component {
  @service currentUser;

  get view() {
    const {
      outcome,
      detail,
      verdict,
      confidence,
      lifts_silence,
      custom_instructions_used,
    } = this.args.assessment;
    const uncertain = outcome === "uncertain";
    const likely = detail === "action_uncertain" && verdict;
    const badge = likely && verdict === "spam" ? "spam" : outcome;
    const label = !uncertain && verdict ? verdict : outcome;
    const percent = detail !== "refused" && formatConfidence(confidence);

    return {
      icon: ICONS[badge],
      mod: `--${badge.replaceAll("_", "-")}`,
      label: likely
        ? i18n(`${PREFIX}.likely_${verdict}`, { percent })
        : i18n(`${PREFIX}.outcome_${label}`),
      meta: [
        ...this.#details(percent),
        lifts_silence && i18n(`${PREFIX}.lifts_silence`),
        custom_instructions_used && i18n(`${PREFIX}.custom_instructions`),
      ]
        .filter(Boolean)
        .join(" · "),
      canEdit:
        uncertain && this.args.showInstructionsLink && this.currentUser?.admin,
    };
  }

  #details(percent) {
    const { outcome, detail, verdict, action_confidence, ranked_action_label } =
      this.args.assessment;
    if (ranked_action_label) {
      return [
        i18n(`${PREFIX}.ranked_action`, {
          action: ranked_action_label,
          percent: formatConfidence(action_confidence, true),
        }),
      ];
    }

    const action = formatConfidence(action_confidence);
    if (detail === "action_uncertain") {
      return [i18n(`${PREFIX}.outcome_action_uncertain`), action];
    }

    const explanation = outcome === "waiting" ? outcome : detail;
    return [
      outcome === "uncertain" && verdict && percent
        ? i18n(`${PREFIX}.verdict`, {
            verdict: i18n(`${PREFIX}.outcome_${verdict}`),
            percent,
          })
        : percent,
      action && i18n(`${PREFIX}.action_confidence`, { percent: action }),
      explanation && i18n(`${PREFIX}.details.${explanation}`),
    ];
  }

  <template>
    {{#let this.view as |v|}}
      <div class="ai-review-assessment {{v.mod}}">
        <span class="ai-review-assessment__badge">{{dIcon v.icon}}
          {{v.label}}</span>
        {{#if v.meta}}<span
            class="ai-review-assessment__meta"
          >{{v.meta}}</span>{{/if}}
        {{#if v.canEdit}}<a
            class="ai-review-assessment__instructions"
            href={{instructionsUrl}}
          >{{i18n
              "discourse_ai.review_assessment.edit_instructions"
            }}</a>{{/if}}
      </div>
    {{/let}}
  </template>
}
