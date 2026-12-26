import { action } from "@ember/object";
import { bind } from "discourse/lib/decorators";
import { loadReviewQueue, setupReviewQueue } from "discourse/lib/review-queue";
import DiscourseRoute from "discourse/routes/discourse";

export default class ReviewIndex extends DiscourseRoute {
  queryParams = {
    score_type: { refreshModel: true },
    additional_filters: { refreshModel: true },
  };

  get _reviewableCountsChannel() {
    return `/reviewable_counts/${this.currentUser.id}`;
  }

  model(params) {
    return loadReviewQueue(this.store, params);
  }

  setupController(controller, model) {
    setupReviewQueue(controller, model, this.currentUser);
  }

  activate() {
    this.messageBus.subscribe(
      this._reviewableCountsChannel,
      this._updateReviewables
    );
  }

  deactivate() {
    this.messageBus.unsubscribe(
      this._reviewableCountsChannel,
      this._updateReviewables
    );
  }

  @action
  refreshRoute() {
    this.refresh();
  }

  @bind
  _updateReviewables(data) {
    if (data.updates) {
      this.controller.updateStatuses(data.updates);
    }
  }
}
