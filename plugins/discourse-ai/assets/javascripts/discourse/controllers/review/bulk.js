import { tracked } from "@glimmer/tracking";
import Controller from "@ember/controller";
import { action } from "@ember/object";
import { service } from "@ember/service";

export default class ReviewBulkController extends Controller {
  @service router;

  @tracked outcome = null;
  @tracked page = 1;
  @tracked score_type = null;
  @tracked summaryRefreshKey = 0;

  queryParams = ["outcome", "score_type", "page"];

  @action
  applyFilter(patch) {
    this.router.transitionTo("review.bulk", {
      queryParams: { ...patch, page: 1 },
    });
  }

  @action
  changePage(delta) {
    this.router.transitionTo("review.bulk", {
      queryParams: { page: this.model.page + delta },
    });
  }

  @action
  refreshSummary() {
    this.summaryRefreshKey++;
  }
}
