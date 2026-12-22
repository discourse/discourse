import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { untrack } from "@glimmer/validator";
import { action } from "@ember/object";
import { getOwner } from "@ember/owner";
import { debounce } from "@ember/runloop";
import { service } from "@ember/service";
import AdminLoadedContent from "discourse/admin/components/admin-loaded-content";
import ReviewIndex from "discourse/components/reviewable/index";
import ReviewIndexController from "discourse/controllers/review/index";
import { popupAjaxError } from "discourse/lib/ajax-error";
import { bind } from "discourse/lib/decorators";
import { loadReviewQueue, setupReviewQueue } from "discourse/lib/review-queue";

// Today's /review controller, without its route: the tab's query params
// stand in for the route's.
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

// Spike: Review › Queue is today's review queue, inside the
// admin; its filters live in the tab's query params, like /review's.
export default class AdminFeatureReviewQueue extends Component {
  @service currentUser;
  @service messageBus;
  @service store;

  @tracked loaded = false;

  queue = ReviewQueue.create(getOwner(this).ownerInjection(), {
    onRefresh: () => {
      this.args.onChangeQueryParams?.(this.#urlParams);
      this.refresh();
    },
  });

  // Read before the constructor seeds the filters, without tracking them.
  #defaults = untrack(() => this.queue.getProperties(this.queue.queryParams));

  constructor() {
    super(...arguments);
    const queryParams = this.args.queryParams ?? {};
    for (const name of this.queue.queryParams) {
      if (queryParams[name] != null) {
        this.queue.set(name, queryParams[name]);
      }
    }
    this.messageBus.subscribe(this.#channel, this.updateReviewables);
  }

  willDestroy() {
    super.willDestroy(...arguments);
    this.messageBus.unsubscribe(this.#channel, this.updateReviewables);
    this.queue.destroy();
  }

  get #params() {
    return this.queue.getProperties(this.queue.queryParams);
  }

  // Defaults stay out of the URL, as with a route's query params.
  get #urlParams() {
    const params = this.#params;
    for (const [name, value] of Object.entries(params)) {
      if (value === this.#defaults[name]) {
        params[name] = null;
      }
    }
    return params;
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

  @action
  async load() {
    const model = await loadReviewQueue(this.store, this.#params);
    if (!this.isDestroying) {
      setupReviewQueue(this.queue, model, this.currentUser);
      this.loaded = true;
    }
  }

  async refresh() {
    try {
      await this.load();
    } catch (error) {
      popupAjaxError(error);
    }
  }

  <template>
    <AdminLoadedContent @load={{this.load}} @loaded={{this.loaded}}>
      <div class="reviewable admin-feature-review-queue">
        <ReviewIndex @controller={{this.queue}} />
      </div>
    </AdminLoadedContent>
  </template>
}
