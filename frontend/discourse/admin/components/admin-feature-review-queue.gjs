import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { getOwner } from "@ember/owner";
import { debounce } from "@ember/runloop";
import { service } from "@ember/service";
import ReviewIndex from "discourse/components/reviewable/index";
import ReviewIndexController from "discourse/controllers/review/index";
import { popupAjaxError } from "discourse/lib/ajax-error";
import { bind } from "discourse/lib/decorators";
import { loadReviewQueue, setupReviewQueue } from "discourse/lib/review-queue";
import DConditionalLoadingSpinner from "discourse/ui-kit/d-conditional-loading-spinner";

// Today's /review controller, without its route: filters reload the list
// in place instead of changing the URL.
// `onRefresh` comes from create(): a class field would reset it.
class ReviewQueue extends ReviewIndexController {
  refreshModel() {
    debounce(this, this.onRefresh, 1);
  }

  @action
  refresh() {
    super.refresh();
    this.refreshModel();
  }
}

// Spike: Moderation › Review › Queue is today's review queue, inside the
// admin.
export default class AdminFeatureReviewQueue extends Component {
  @service currentUser;
  @service messageBus;
  @service store;

  @tracked loaded = false;

  queue = ReviewQueue.create(getOwner(this).ownerInjection(), {
    onRefresh: () => this.load(),
  });

  constructor() {
    super(...arguments);
    this.messageBus.subscribe(this.#channel, this.updateReviewables);
    this.load();
  }

  willDestroy() {
    super.willDestroy(...arguments);
    this.messageBus.unsubscribe(this.#channel, this.updateReviewables);
    this.queue.destroy();
  }

  get #channel() {
    return `/reviewable_counts/${this.currentUser.id}`;
  }

  @bind
  updateReviewables(data) {
    if (data.updates) {
      this.queue.updateStatuses(data.updates);
    }
  }

  async load() {
    const params = this.queue.getProperties(this.queue.queryParams);
    try {
      const model = await loadReviewQueue(this.store, params);
      if (!this.isDestroying) {
        setupReviewQueue(this.queue, model, this.currentUser);
        this.loaded = true;
      }
    } catch (error) {
      popupAjaxError(error);
    }
  }

  <template>
    <DConditionalLoadingSpinner @condition={{if this.loaded false true}}>
      <div class="reviewable">
        <ReviewIndex @controller={{this.queue}} />
      </div>
    </DConditionalLoadingSpinner>
  </template>
}
