import Component from "@glimmer/component";
import { service } from "@ember/service";
import AiReviewAssessment, {
  currentAiAssessment,
} from "../../components/ai-review-assessment.gjs";

export default class AiReviewHeader extends Component {
  @service router;

  get current() {
    const { reviewable } = this.args.outletArgs;
    if (!reviewable.last_performing_username) {
      return currentAiAssessment(reviewable);
    }
  }

  <template>
    {{#let this.current as |cur|}}
      {{#if cur.assessment}}
        <AiReviewAssessment
          class="ai-review-header"
          @actionLabel={{cur.actionLabel}}
          @assessment={{cur.assessment}}
          @showInstructionsLink={{eq
            this.router.currentRouteName
            "review.show"
          }}
        />
      {{/if}}
    {{/let}}
  </template>
}
