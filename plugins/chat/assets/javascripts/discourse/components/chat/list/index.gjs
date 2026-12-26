import Component from "@glimmer/component";
import { action } from "@ember/object";
import { modifier } from "ember-modifier";
import discourseDebounce from "discourse/lib/debounce";
import isElementInViewport from "discourse/lib/is-element-in-viewport";
import DConditionalLoadingSpinner from "discourse/ui-kit/d-conditional-loading-spinner";
import dObserveIntersection from "discourse/ui-kit/modifiers/d-observe-intersection";
import { CHAT_INPUT_DELAY } from "discourse/plugins/chat/discourse/lib/chat-constants";
import EmptyState from "./empty-state.gjs";
import Item from "./item.gjs";

export default class List extends Component {
  // Re-runs when the collection is swapped (e.g. on filter change) so the new
  // one loads even if the container size stays the same.
  fill = modifier((element, [collection]) => {
    this.resizeObserver = new ResizeObserver(() => {
      if (isElementInViewport(element)) {
        this.loadCollection(collection);
      }
    });

    this.resizeObserver.observe(element);

    return () => {
      this.resizeObserver.disconnect();
    };
  });

  get itemComponent() {
    return this.args.itemComponent ?? Item;
  }

  get collectionItemsMaybeFiltered() {
    const collection = this.args.collection;
    const filterFn = this.args.filterFn;

    if (filterFn) {
      return filterFn(collection.items);
    } else {
      return collection.items;
    }
  }

  @action
  loadMore(entry) {
    if (entry.isIntersecting) {
      this.loadCollection();
    }
  }

  loadCollection(collection = this.args.collection) {
    discourseDebounce(
      this,
      this.debouncedLoadCollection,
      collection,
      CHAT_INPUT_DELAY
    );
  }

  async debouncedLoadCollection(collection) {
    await collection.load({ limit: 10 }).catch(() => {});
  }

  <template>
    <div class="c-list">
      <div
        class={{if @collection.fetchedOnce "--loaded"}}
        ...attributes
        {{this.fill @collection}}
      >
        {{#each this.collectionItemsMaybeFiltered as |item|}}
          {{yield (hash Item=(component this.itemComponent item=item))}}
        {{else}}
          {{#if @collection.fetchedOnce}}
            {{yield (hash EmptyState=EmptyState)}}
          {{/if}}
        {{/each}}
      </div>

      <div
        aria-hidden="true"
        {{dObserveIntersection
          this.loadMore
          threshold=0
          isLoading=@collection.loading
        }}
      >
        <br />
      </div>

      <DConditionalLoadingSpinner @condition={{@collection.loading}} />
    </div>
  </template>
}
