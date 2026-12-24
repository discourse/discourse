import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { untrack } from "@glimmer/validator";
import { action, computed } from "@ember/object";
import { getOwner } from "@ember/owner";
import didUpdate from "@ember/render-modifiers/modifiers/did-update";
import { debounce } from "@ember/runloop";
import { service } from "@ember/service";
import { isPresent } from "@ember/utils";
import AdminLoadedContent from "discourse/admin/components/admin-loaded-content";
import ReviewIndex from "discourse/components/reviewable/index";
import ReviewIndexController from "discourse/controllers/review/index";
import { popupAjaxError } from "discourse/lib/ajax-error";
import { bind } from "discourse/lib/decorators";
import { loadReviewQueue, setupReviewQueue } from "discourse/lib/review-queue";
import DPageSubheader from "discourse/ui-kit/d-page-subheader";

const DEFAULT_STATUS = "pending";

const PARAMS = [
  "type",
  "category_id",
  "topic_id",
  "username",
  "reviewed_by",
  "claimed_by",
  "flagged_by",
  "from_date",
  "to_date",
  "additional_filters",
  "score_type",
];

const FILTERS = [
  "filterStatus",
  "filterType",
  "filterPriority",
  "filterCategoryId",
  "filterUsername",
  "filterReviewedBy",
  "filterClaimedBy",
  "filterFlaggedBy",
  "filterScoreType",
  "filterFromDate",
  "filterToDate",
  "filterSortOrder",
];

// Today's /review controller, without its route: the tab's query params
// stand in for the route's.
// `onRefresh` comes from create(): a class field would reset it.
class ReviewQueue extends ReviewIndexController {
  // The filters picked, as they are compared to the ones applied.
  get picked() {
    return FILTERS.map((name) => {
      const value = this[name];
      return isPresent(value) ? String(value) : null;
    }).join("|");
  }

  @computed(...PARAMS, "status", "priority")
  get hasFilters() {
    return (
      this.status !== DEFAULT_STATUS ||
      this.priority !== this.siteSettings.reviewable_default_visibility ||
      PARAMS.some((name) => isPresent(this[name]))
    );
  }

  // The order stays, as it isn't a filter.
  @action
  resetFilters() {
    this.setProperties({
      ...Object.fromEntries(FILTERS.map((name) => [name, null])),
      filterStatus: DEFAULT_STATUS,
      filterPriority: this.siteSettings.reviewable_default_visibility,
      filterSortOrder: this.filterSortOrder,
      topic_id: null,
      additionalFilters: {},
    });
    this.refresh();
  }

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

  #applied;
  #sequence = 0;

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
    const sequence = ++this.#sequence;
    const model = await loadReviewQueue(this.store, this.#params);
    // A slower, earlier answer would also bring back its filters.
    if (!this.isDestroying && sequence === this.#sequence) {
      setupReviewQueue(this.queue, model, this.currentUser);
      this.#applied = this.queue.picked;
      this.loaded = true;
    }
  }

  // Loading the queue also sets its filters.
  @action
  applyFilters() {
    if (this.queue.picked !== this.#applied) {
      this.#applied = this.queue.picked;
      this.queue.refresh();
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
      <DPageSubheader>
        <:actions as |actions|>
          <actions.Default
            class="refresh"
            @action={{this.queue.refresh}}
            @icon="arrows-rotate"
            @label="review.filters.refresh"
          />
        </:actions>
      </DPageSubheader>
      <div
        class="reviewable admin-feature-review-queue"
        {{didUpdate
          this.applyFilters
          this.queue.filterStatus
          this.queue.filterType
          this.queue.filterPriority
          this.queue.filterCategoryId
          this.queue.filterUsername
          this.queue.filterReviewedBy
          this.queue.filterClaimedBy
          this.queue.filterFlaggedBy
          this.queue.filterScoreType
          this.queue.filterFromDate
          this.queue.filterToDate
          this.queue.filterSortOrder
        }}
      >
        <ReviewIndex @controller={{this.queue}} />
      </div>
    </AdminLoadedContent>
  </template>
}
