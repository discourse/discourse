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
import { popupAjaxError } from "discourse/lib/ajax-error";
import { bind } from "discourse/lib/decorators";
import { loadReviewQueue, setupReviewQueue } from "discourse/lib/review-queue";
import DPageSubheader from "discourse/ui-kit/d-page-subheader";

const DEFAULT_STATUS = "pending";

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

// The query params that are empty until a filter sets them.
const EMPTY_PARAMS = [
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
    // The filters picked, to compare with the ones applied.
    @computed(...FILTERS)
    get picked() {
      return FILTERS.map((name) => {
        const value = this.get(name);
        return isPresent(value) ? String(value) : null;
      }).join("|");
    }

    // Its presence gives the filters a reset button instead of Refresh.
    @computed(...EMPTY_PARAMS, "status", "priority")
    get hasFilters() {
      return (
        this.status !== DEFAULT_STATUS ||
        this.priority !== this.siteSettings.reviewable_default_visibility ||
        EMPTY_PARAMS.some((name) => isPresent(this.get(name)))
      );
    }

    // Today's keeps the picked dates under names nothing reads.
    @action
    setRange({ from, to }) {
      this.setProperties({ filterFromDate: from, filterToDate: to });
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
  };
  return ReviewQueue;
}

/**
 * Today's review queue (/review) in the Moderation › Review › Queue tab. Its
 * filters apply as soon as they're picked, and are the tab's query params;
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
    const sequence = ++this.#sequence;
    const model = await loadReviewQueue(this.store, this.#params);
    // A slower, earlier answer would also bring back its filters.
    if (this.isDestroying || sequence !== this.#sequence) {
      return;
    }
    setupReviewQueue(this.queue, model, this.currentUser);
    this.queue.set("filterClaimedBy", model.resultSetMeta.claimed_by);
    this.#applied = this.queue.picked;
    this.loaded = true;
  }

  // Loading the queue sets its filters too, which has nothing to apply.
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

  #component(name) {
    return getOwner(this).resolveRegistration(`component:${name}`);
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
        {{didUpdate this.applyFilters this.queue.picked}}
      >
        <this.UnknownTypes @controller={{this.queue}} />
        <this.ReviewIndex @controller={{this.queue}} />
      </div>
    </AdminLoadedContent>
  </template>
}
