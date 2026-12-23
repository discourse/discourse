import Component from "@glimmer/component";
import { action } from "@ember/object";
import { PENDING } from "discourse/models/reviewable";
import DButton from "discourse/ui-kit/d-button";
import { i18n } from "discourse-i18n";
import {
  assessmentStyle,
  currentAiAssessment,
  markAiSuggestionAttempted,
} from "../../components/ai-review-assessment.gjs";

function buttonClass(assessment) {
  return assessment.destructive
    ? "btn-danger"
    : assessmentStyle(assessment).buttonClass;
}

export default class AiSuggestedAction extends Component {
  get current() {
    return currentAiAssessment(this.args.outletArgs.reviewable);
  }

  @action
  async perform() {
    const { assessment, action: suggested } = this.current;
    if (!suggested) {
      return;
    }
    const { performAction, reviewable } = this.args.outletArgs;
    // The composer deliberately replaces the assessed content before submitting.
    if (suggested.client_action === "edit") {
      return performAction(suggested);
    }
    await performAction(suggested, {
      actionParams: {
        ai_inline_suggestion_id: assessment.suggestion_id,
        ai_lifts_silence: assessment.lifts_silence,
      },
    });
    // Restores the native button when the server rejected a stale suggestion.
    if (reviewable.status === PENDING) {
      markAiSuggestionAttempted(assessment.suggestion_id);
    }
  }

  <template>
    {{#let this.current as |cur|}}
      {{#if (and cur.action @outletArgs.performAction)}}
        <DButton
          class="ai-suggested-action {{buttonClass cur.assessment}}"
          @action={{this.perform}}
          @disabled={{@outletArgs.disabled}}
          @icon="discourse-sparkles"
          @translatedAriaLabel={{i18n
            "discourse_ai.apply_review_suggestion"
            action=cur.actionLabel
          }}
          @translatedLabel={{cur.actionLabel}}
        />
      {{/if}}
    {{/let}}
  </template>
}
