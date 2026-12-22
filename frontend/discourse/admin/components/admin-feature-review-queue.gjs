import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { untrack } from "@glimmer/validator";
import { action } from "@ember/object";
import { getOwner } from "@ember/owner";
import { debounce } from "@ember/runloop";
import { service } from "@ember/service";
import AdminLoadedContent from "discourse/admin/components/admin-loaded-content";
import { popupAjaxError } from "discourse/lib/ajax-error";
import { bind } from "discourse/lib/decorators";
import { loadReviewQueue, setupReviewQueue } from "discourse/lib/review-queue";

// Today's /review controller without its route: the tab's query params stand
// in for the route's. `onRefresh` comes from create(), as a class field would
// reset it. Today's review code is resolved by name, not imported: an import
// would make the admin bundle share it with the initial load, which moves it
// out of the main chunk and makes the initial load bigger.
let ReviewQueue;

function reviewQueueClass(owner) {
  ReviewQueue ??= class extends (
    owner.resolveRegistration("controller:review/index")
  ) {
    refreshModel() {
      debounce(this, this.onRefresh, 1);
    }

    @action
    refresh() {
      super.refresh();
      this.refreshModel();
    }
  };
  return ReviewQueue;
}

/**
 * Today's review queue (/review) in the Moderation › Review › Queue tab. Its
 * filters are the tab's query params, read on load and written on refresh;
 * filters at their default stay out of the URL, as on /review. Like /review,
 * it follows the current user's reviewable updates on the message bus.
 */
export default class AdminFeatureReviewQueue extends Component {
  @service currentUser;
  @service messageBus;
  @service store;

  @tracked loaded = false;

  ReviewIndex = this.#component("reviewable/index");
  UnknownTypes = this.#component("reviewable/unknown-types");

  queue = reviewQueueClass(getOwner(this)).create(
    getOwner(this).ownerInjection(),
    {
      onRefresh: () => {
        this.args.onChangeQueryParams?.(this.#urlParams);
        this.refresh();
      },
    }
  );

  // Read before the constructor sets the filters, without tracking them.
  #defaults = untrack(() => this.#params);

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

  get #channel() {
    return `/reviewable_counts/${this.currentUser.id}`;
  }

  get #params() {
    return this.queue.getProperties(this.queue.queryParams);
  }

  get #urlParams() {
    const params = this.#params;
    for (const [name, value] of Object.entries(params)) {
      if (value === this.#defaults[name]) {
        params[name] = null;
      }
    }
    return params;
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

  #component(name) {
    return getOwner(this).resolveRegistration(`component:${name}`);
  }

  <template>
    <AdminLoadedContent @load={{this.load}} @loaded={{this.loaded}}>
      <div class="reviewable">
        <this.UnknownTypes @controller={{this.queue}} />
        <this.ReviewIndex @controller={{this.queue}} />
      </div>
    </AdminLoadedContent>
  </template>
}
