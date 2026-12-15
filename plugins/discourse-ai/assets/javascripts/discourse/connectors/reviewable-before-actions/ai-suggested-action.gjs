import Component from "@glimmer/component";
import { action } from "@ember/object";
import { PENDING } from "discourse/models/reviewable";
import DButton from "discourse/ui-kit/d-button";
import { i18n } from "discourse-i18n";
import AiReviewAssessment, {
  currentAiAssessment,
  markAiSuggestionAttempted,
} from "../../components/ai-review-assessment.gjs";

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
      {{#if cur.assessment}}
        <AiReviewAssessment
          @assessment={{cur.assessment}}
          @showInstructionsLink={{true}}
        />
      {{/if}}
      {{#if (and cur.action @outletArgs.performAction)}}
        <DButton
          class="ai-suggested-action
            {{if cur.assessment.destructive 'btn-danger' 'btn-primary'}}"
          @action={{this.perform}}
          @disabled={{@outletArgs.disabled}}
          @icon="discourse-sparkles"
          @translatedAriaLabel={{i18n
            "discourse_ai.apply_review_suggestion"
            action=cur.assessment.label
          }}
          @translatedLabel={{cur.assessment.label}}
        />
      {{/if}}
    {{/let}}
  </template>
}
