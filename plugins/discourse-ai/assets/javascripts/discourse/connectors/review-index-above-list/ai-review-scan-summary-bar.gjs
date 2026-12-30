import Component from "@glimmer/component";
import AiReviewScanSummary from "../../components/ai-review-scan-summary.gjs";

export default class AiReviewScanSummaryBar extends Component {
  static shouldRender(args, { currentUser, siteSettings }) {
    return Boolean(
      currentUser?.can_review &&
      siteSettings.ai_reviewable_action_suggestions_enabled
    );
  }

  <template>
    {{#if (eq @outletArgs.controller.status "pending")}}
      <AiReviewScanSummary
        @additionalFilters={{@outletArgs.controller.additionalFilters}}
        @outcome={{@outletArgs.controller.additionalFilters.ai_outcome}}
        @refreshKey={{hash
          list=@outletArgs.controller.reviewables
          length=@outletArgs.controller.reviewables.content.length
        }}
        @scoreType={{@outletArgs.controller.score_type}}
      />
    {{/if}}
  </template>
}
