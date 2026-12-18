import Component from "@glimmer/component";
import { LinkTo } from "@ember/routing";
import { service } from "@ember/service";
import { isPresent } from "@ember/utils";
import dConcatClass from "discourse/ui-kit/helpers/d-concat-class";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import { i18n } from "discourse-i18n";

export default class AiReviewBulkNavItem extends Component {
  static shouldRender(args, { currentUser, siteSettings }) {
    return Boolean(
      currentUser?.can_review &&
      siteSettings.ai_reviewable_action_suggestions_enabled
    );
  }

  @service router;

  get active() {
    return this.router.isActive("review.bulk");
  }

  get query() {
    const qp = this.router.currentRoute?.queryParams || {};
    const score_type = isPresent(qp.score_type) ? String(qp.score_type) : null;

    if (this.router.currentRouteName === "review.index") {
      let outcome = null;
      try {
        outcome = JSON.parse(qp.additional_filters || "{}")?.ai_outcome || null;
      } catch {}
      return { outcome, score_type, page: 1 };
    }
    if (this.active) {
      return {
        outcome: qp.outcome || null,
        score_type,
        page: parseInt(qp.page, 10) || 1,
      };
    }
    return { outcome: null, score_type: null, page: 1 };
  }

  <template>
    <li
      class={{dConcatClass (if this.active "active") "ai-review-bulk-nav-item"}}
    >
      <LinkTo
        @current-when={{this.active}}
        @query={{this.query}}
        @route="review.bulk"
      >
        {{dIcon "discourse-sparkles"}}
        {{i18n "discourse_ai.review_bulk.title"}}
      </LinkTo>
    </li>
  </template>
}
