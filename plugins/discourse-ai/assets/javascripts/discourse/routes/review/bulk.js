import { service } from "@ember/service";
import { isPresent } from "@ember/utils";
import { actionModalClassMap } from "discourse/components/reviewable/item";
import { ajax } from "discourse/lib/ajax";
import DiscourseRoute from "discourse/routes/discourse";

export default class ReviewBulk extends DiscourseRoute {
  @service router;

  queryParams = {
    eligible_only: { refreshModel: true },
    outcome: { refreshModel: true },
    score_type: { refreshModel: true },
    page: { refreshModel: true },
  };

  model({ eligible_only, outcome, score_type, page }) {
    const data = { page: Math.max(1, parseInt(page, 10) || 1) };
    if (eligible_only) {
      data.eligible_only = true;
      data.modal_actions = Object.keys(actionModalClassMap);
    }
    if (isPresent(outcome)) {
      data.outcome = outcome;
    }
    if (isPresent(score_type)) {
      data.score_type = score_type;
    }
    return ajax("/review/bulk.json", { data });
  }

  redirect(model) {
    if (model.page > model.pages) {
      this.router.replaceWith("review.bulk", {
        queryParams: { page: model.pages },
      });
    }
  }
}
