/* eslint-disable ember/no-side-effects */
import Component from "@glimmer/component";
import { cached, tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import didInsert from "@ember/render-modifiers/modifiers/did-insert";
import { schedule } from "@ember/runloop";
import { service } from "@ember/service";
import { trustHTML } from "@ember/template";
import { TrackedAsyncData } from "ember-async-data";
import DMenu from "discourse/float-kit/components/d-menu";
import discourseDebounce from "discourse/lib/debounce";
import deprecated from "discourse/lib/deprecated";
import { INPUT_DELAY } from "discourse/lib/environment";
import { makeArray } from "discourse/lib/helpers";
import identifySource from "discourse/lib/source-identifier";
import DButton from "discourse/ui-kit/d-button";
import DDropdownMenu from "discourse/ui-kit/d-dropdown-menu";
import DTextField from "discourse/ui-kit/d-text-field";
import dConcatClass from "discourse/ui-kit/helpers/d-concat-class";
import dElement from "discourse/ui-kit/helpers/d-element";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import dScrollIntoView from "discourse/ui-kit/modifiers/d-scroll-into-view";
import { i18n } from "discourse-i18n";

let reported = false;

/** Clears the render notice's deduplication between tests. */
export function resetMultiSelectNotices() {
  reported = false;
}

class Skeleton extends Component {
  get width() {
    return trustHTML(`width: ${Math.floor(Math.random() * 70) + 20}%`);
  }

  <template>
    <div class="d-multi-select__skeleton">
      <div class="d-multi-select__skeleton-checkbox" />
      <div class="d-multi-select__skeleton-text" style={{this.width}} />
    </div>
  </template>
}

export default class DMultiSelect extends Component {
  @service siteSettings;

  @tracked searchTerm = "";

  /** @type {object | null | undefined} */
  @tracked preselectedItem = null;

  compareKey = "id";
  #promise = null;

  constructor() {
    super(...arguments);
    this.#deprecateRender();
  }

  get hasSelection() {
    return this.args.selection?.length > 0;
  }

  get label() {
    return this.args.label ?? i18n("multi_select.label");
  }

  get noResultsLabel() {
    return this.args.noResultsLabel ?? i18n("multi_select.no_results");
  }

  @cached
  get data() {
    if (this.isDestroying) {
      return;
    }

    let promise = this.#promise?.promise;

    if (promise) {
      this.#debounceSearch();
    } else {
      let resolve, reject;

      promise = new Promise((res, rej) => {
        this.#debounceSearch();
        resolve = res;
        reject = rej;
      });

      this.#promise = { promise, resolve, reject };
    }

    return new TrackedAsyncData(promise);
  }

  get availableOptions() {
    if (!this.data.isResolved || !this.data.value) {
      return this.data.value;
    }

    return this.data.value.filter(
      (item) =>
        !this.args.selection?.some((selected) => this.compare(item, selected))
    );
  }

  @action
  search(event) {
    this.preselectedItem = null;
    this.searchTerm = event.target.value;
  }

  @action
  focus(input) {
    // Reset preselection on dropdown open to prevent unwanted scrolling
    this.preselectedItem = null;
    input.focus({ preventScroll: true });
  }

  @action
  handleKeydown(event) {
    if (!this.data.isResolved) {
      return;
    }

    if (event.key === "Enter") {
      event.preventDefault();
      event.stopPropagation();

      // Only toggle if we have a preselected item and it's in the available options
      if (
        this.preselectedItem &&
        this.availableOptions?.some((item) =>
          this.compare(item, this.preselectedItem)
        )
      ) {
        this.toggle(this.preselectedItem, event);
      }
    }

    if (event.key === "ArrowDown") {
      event.preventDefault();

      if (!this.availableOptions?.length) {
        return;
      }

      if (this.preselectedItem === null) {
        this.preselectedItem = this.availableOptions[0];
      } else {
        const currentIndex = this.availableOptions.findIndex((item) =>
          this.compare(item, this.preselectedItem)
        );

        if (currentIndex < this.availableOptions.length - 1) {
          this.preselectedItem = this.availableOptions[currentIndex + 1];
        }
      }
    }

    if (event.key === "ArrowUp") {
      event.preventDefault();

      if (!this.availableOptions?.length) {
        return;
      }

      if (this.preselectedItem === null) {
        this.preselectedItem = this.availableOptions[0];
      } else {
        const currentIndex = this.availableOptions.findIndex((item) =>
          this.compare(item, this.preselectedItem)
        );

        if (currentIndex > 0) {
          this.preselectedItem = this.availableOptions[currentIndex - 1];
        }
      }
    }
  }

  @action
  remove(selectedItem, event) {
    event?.stopPropagation();

    if (this.args.disabled || selectedItem.preventRemoval) {
      return;
    }

    // Reset preselected item since the available options will change
    this.preselectedItem = null;

    this.args.onChange?.(
      this.args.selection?.filter((item) => !this.compare(item, selectedItem))
    );
  }

  @action
  toggle(result, event) {
    event?.stopPropagation();

    const currentSelection = makeArray(this.args.selection);

    // Check if item is already selected
    if (currentSelection.some((item) => this.compare(item, result))) {
      return; // Don't add duplicates
    }

    // Reset preselected item since the available options will change
    this.preselectedItem = null;

    this.args.onChange?.(currentSelection.concat(result));
  }

  @action
  compare(a, b) {
    if (this.args.compareFn) {
      return this.args.compareFn(a, b);
    } else {
      return a[this.compareKey] === b[this.compareKey];
    }
  }

  getDisplayText(item) {
    return item?.name;
  }

  @action
  removeLabel(item) {
    if (!this.args.disabled && !item.preventRemoval) {
      return i18n("multi_select.remove_item", {
        name: this.getDisplayText(item),
      });
    }
  }

  #debounceSearch() {
    discourseDebounce(
      this,
      this.#resolveAsyncData,
      this.args.loadFn,
      this.searchTerm,
      INPUT_DELAY
    );
  }

  #resolveAsyncData(asyncData, context) {
    const { resolve, reject } = this.#promise;

    return asyncData(context)
      .then(resolve)
      .catch(reject)
      .finally(() => {
        this.#promise = null;
      });
  }

  /**
   * Core renders the new select controls while the flag is on, so a render then comes from
   * third-party code. Reported once, after rendering; the notice names the theme or plugin only
   * when its code is on the stack, which a template render's is not.
   */
  #deprecateRender() {
    if (!this.siteSettings.enable_new_select_controls || reported) {
      return;
    }
    reported = true;
    // Captured now, before deferral loses the caller's stack.
    const source = identifySource(new Error());

    schedule("afterRender", () => {
      deprecated(
        "`DMultiSelect` (imported from `discourse/ui-kit/d-multi-select`) is deprecated while `enable_new_select_controls` is on. Use `DSelect` from `discourse/ui-kit/select/d-select` with `@multiple={{true}}` instead.",
        {
          id: "discourse.legacy-select.multi-select",
          since: "2027.1.0",
          url: "https://meta.discourse.org/t/-/420984",
          source,
        }
      );
    });
  }

  <template>
    <DMenu
      ...attributes
      @allowedPlacements={{@allowedPlacements}}
      @contentClass={{if
        (has-block "footer")
        "d-multi-select-menu--with-footer"
      }}
      @disabled={{@disabled}}
      @identifier="d-multi-select"
      @matchTriggerMinWidth={{@matchTriggerMinWidth}}
      @matchTriggerWidth={{@matchTriggerWidth}}
      @offset={{@offset}}
      @onRegisterApi={{@onRegisterDMenuApi}}
      @placement={{@placement}}
      @triggerClass={{dConcatClass
        (if this.hasSelection "--has-selection")
        (if @disabled "--disabled")
      }}
      @triggerComponent={{dElement "div"}}
      @visibilityOptimizer={{@visibilityOptimizer}}
    >
      <:trigger as |trigger|>
        {{#if @selection}}
          <div
            aria-label={{this.label}}
            class="d-multi-select-trigger__selection"
            role="group"
          >
            {{#each @selection as |item|}}
              <button
                aria-disabled={{if item.preventRemoval "true"}}
                aria-label={{this.removeLabel item}}
                class="d-multi-select-trigger__selected-item"
                disabled={{@disabled}}
                title={{this.getDisplayText item}}
                type="button"
                {{on "click" (fn this.remove item)}}
              >
                <span class="d-multi-select-trigger__selection-label">{{yield
                    item
                    to="selection"
                  }}</span>

                {{#unless (or @disabled item.preventRemoval)}}
                  {{dIcon
                    "xmark"
                    class="d-multi-select-trigger__remove-selection-icon"
                  }}
                {{/unless}}
              </button>
            {{/each}}
          </div>
        {{else}}
          <span class="d-multi-select-trigger__label">{{this.label}}</span>
        {{/if}}

        <DButton
          class="d-multi-select-trigger__expand-btn btn-transparent"
          @action={{@componentArgs.show}}
          @ariaExpanded={{trigger.expanded}}
          @disabled={{@disabled}}
          @icon="angle-down"
          @translatedAriaLabel={{this.label}}
        />
      </:trigger>
      <:content as |menuApi|>
        <DDropdownMenu
          class={{dConcatClass
            "d-multi-select__content"
            (if (has-block "footer") "--with-footer")
            @contentClass
          }}
          as |menu|
        >
          <menu.item class="d-multi-select__search-container">
            {{dIcon "magnifying-glass"}}
            <DTextField
              autocomplete="off"
              class="d-multi-select__search-input"
              @placeholder={{i18n "multi_select.search"}}
              @type="search"
              @value={{readonly this.searchTerm}}
              {{on "input" this.search}}
              {{on "keydown" this.handleKeydown}}
              {{didInsert this.focus}}
            />
          </menu.item>

          <menu.divider />

          {{#if this.data.isPending}}
            <div class="d-multi-select__skeletons">
              <Skeleton />
              <Skeleton />
              <Skeleton />
              <Skeleton />
              <Skeleton />
            </div>
          {{else if this.data.isRejected}}
            <div class="d-multi-select__error">
              {{yield this.data.error to="error"}}
            </div>
          {{else if this.data.isResolved}}
            {{#if this.availableOptions.length}}
              <ul class="d-multi-select__search-results">
                {{#each this.availableOptions as |result|}}
                  <menu.item
                    class={{dConcatClass
                      "d-multi-select__result"
                      (if (eq result this.preselectedItem) "--preselected" "")
                    }}
                    role="button"
                    title={{this.getDisplayText result}}
                    {{dScrollIntoView (eq result this.preselectedItem)}}
                    {{on "mouseenter" (fn (mut this.preselectedItem) result)}}
                    {{on "click" (fn this.toggle result)}}
                  >
                    <span class="d-multi-select__result-label">
                      {{yield result to="result"}}
                    </span>
                  </menu.item>
                {{/each}}
              </ul>
            {{else}}
              <div class="d-multi-select__search-no-results">
                {{this.noResultsLabel}}
              </div>
            {{/if}}
          {{/if}}
          {{#if (has-block "footer")}}
            <menu.divider />
            <menu.item class="d-multi-select__footer">
              {{yield menuApi to="footer"}}
            </menu.item>
          {{/if}}
        </DDropdownMenu>
      </:content>
    </DMenu>
  </template>
}
