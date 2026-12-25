import Component from "@glimmer/component";
import { action } from "@ember/object";
import { schedule } from "@ember/runloop";
import { service } from "@ember/service";
import { trustHTML } from "@ember/template";
import { modifier } from "ember-modifier";
import { resolveAllShortUrls } from "pretty-text/upload-short-url";
import { ajax } from "discourse/lib/ajax";
import { prefersReducedMotion } from "discourse/lib/utilities";
import dConcatClass from "discourse/ui-kit/helpers/d-concat-class";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import { i18n } from "discourse-i18n";
import {
  cookEditedItem,
  editCodeBlock,
  editedItemSource,
} from "../lib/edited-item.js";
import FullPostContent from "../lib/full-post-content.js";
import openSuggestedEditLink from "../lib/open-suggested-edit-link.js";

const STATUS_ICONS = { accepted: "check", mixed: "check", rejected: "xmark" };
const VISIBLE_MARGIN = 12;
// Browsers don't tell when a scroll had nowhere to go.
const SCROLL_TIMEOUT = 600;

export default class SuggestedEditFullPost extends Component {
  @service siteSettings;

  // Takes the HTML only to start over when it is replaced.
  setupContent = modifier((element) => {
    this.#content = new FullPostContent(element);
    this.#requestedSources.clear();
  });

  setupView = modifier((element) => {
    this.#element = element;
    this.#scroller = element.closest(".d-modal__body");
    const unregister = this.args.review.registerView(this);
    const observer = new ResizeObserver(this._measure);
    observer.observe(element);
    observer.observe(this.#scroller);
    this.#scroller.addEventListener("scroll", this._handleScroll, {
      passive: true,
    });
    this.#scroller.addEventListener("scrollend", this._endReveal);
    // Not here, as that would run all of this again for every selection.
    schedule("afterRender", this, this._start);

    return () => {
      observer.disconnect();
      this.#scroller.removeEventListener("scroll", this._handleScroll);
      this.#scroller.removeEventListener("scrollend", this._endReveal);
      clearTimeout(this.#revealTimer);
      unregister();
    };
  });

  showItems = modifier((element, [itemStates]) => {
    itemStates
      .filter(({ variant }) => variant === "edited")
      .forEach((item) => this.#renderEdited(item));
    this.#content.show(itemStates);
    schedule("afterRender", this, this._measure);
  });

  #content;
  #element;
  #isRevealing = false;
  #requestedSources = new Map();
  #revealTimer;
  #scroller;

  get gutterItems() {
    const { itemStates, layout } = this.args.review;
    return itemStates.map((item) => {
      const box = layout?.items[item.index];
      return {
        ...item,
        isHidden: box?.isHidden,
        icon: STATUS_ICONS[item.status],
        statusClass: item.status && `--${item.status}`,
        style: box && trustHTML(`top: ${box.top}px; height: ${box.height}px`),
      };
    });
  }

  @action
  handleClick(event) {
    if (event.target.closest("a[href]")) {
      openSuggestedEditLink(event);
      return;
    }

    const index = this.#content.itemIndexAt(event.target);
    if (index !== null && index !== this.args.review.selectedIndex) {
      this.args.review.select(index, { reveal: false });
    }
  }

  /** @returns {"above" | "below" | null} */
  awayDirection() {
    const marks = this.#selectedMarks();
    if (!marks) {
      return null;
    }

    const { top, bottom } = this.#scroller.getBoundingClientRect();
    if (marks.bottom < top + VISIBLE_MARGIN) {
      return "above";
    }
    return marks.top > bottom - VISIBLE_MARGIN ? "below" : null;
  }

  /** Scrolls to the selected item, once what it shows has rendered. */
  reveal() {
    // Set right away, so scrolling there never looks like leaving it.
    this.#isRevealing = true;
    schedule("afterRender", this, this._scrollToSelected);
  }

  async #renderEdited({ index, changes }) {
    const { review } = this.args;
    const { editedTexts } = review;
    const { container, code } = this.#content.placeOf(index);
    const source = editedItemSource(changes, {
      editedTexts,
      following: review.markdownAfter(changes.at(-1)),
      inList: container === "list",
    });
    if (this.#requestedSources.get(index) === source) {
      return;
    }

    this.#requestedSources.set(index, source);
    const editedCode = code && editCodeBlock(code, changes, editedTexts);
    const nodes = editedCode
      ? [editedCode]
      : await cookEditedItem(source, { container });
    if (this.isDestroying || this.#requestedSources.get(index) !== source) {
      return;
    }

    this.#content.placeEdited(index, nodes);
    this.#content.show(review.itemStates);
    resolveAllShortUrls(ajax, this.siteSettings, this.#element);
    this._measure();
  }

  #endRevealOnceStill() {
    clearTimeout(this.#revealTimer);
    this.#revealTimer = setTimeout(this._endReveal, SCROLL_TIMEOUT);
  }

  #selectedMarks() {
    const { selectedIndex } = this.args.review;
    return selectedIndex === null ? null : this.#content.marksOf(selectedIndex);
  }

  @action
  _endReveal() {
    clearTimeout(this.#revealTimer);
    this.#isRevealing = false;
    this._trackAway();
  }

  @action
  _handleScroll() {
    if (this.#isRevealing) {
      this.#endRevealOnceStill();
    } else {
      this._trackAway();
    }
  }

  @action
  _measure() {
    if (this.isDestroying) {
      return;
    }

    const { review } = this.args;
    review.layout = this.#content.measure(
      review.items.length,
      this.#element,
      this.#scroller
    );
    this._trackAway();
  }

  @action
  _scrollToSelected() {
    const marks = !this.isDestroying && this.#selectedMarks();
    if (!marks) {
      this.#isRevealing = false;
      return;
    }

    const { top, height } = this.#scroller.getBoundingClientRect();
    const { clientHeight, offsetHeight } = this.#scroller;
    // The modal is scaled while it opens.
    const scale = height / offsetHeight || 1;
    // In a long block the change itself matters more than how the block starts.
    const target =
      marks.top - marks.start < height / 2 ? marks.start : marks.top;
    const behavior = prefersReducedMotion() ? "instant" : "smooth";
    this.#scroller.scrollBy({
      top: (target - top) / scale - clientHeight * 0.3,
      behavior,
    });

    if (behavior === "instant") {
      this._endReveal();
    } else {
      this.#endRevealOnceStill();
    }
  }

  @action
  _start() {
    if (this.isDestroying) {
      return;
    }

    // Shortcuts need focus inside, but never take it from another control.
    if (
      [document.body, this.#scroller, null].includes(document.activeElement)
    ) {
      this.#element
        .querySelector(".suggested-edit-full-post__content")
        .focus({ preventScroll: true });
    }

    if (this.awayDirection()) {
      this.reveal();
    }
  }

  @action
  _trackAway() {
    if (!this.#isRevealing) {
      this.args.review.away = this.awayDirection();
    }
  }

  <template>
    {{! The keys belong to the controls and text inside. }}
    {{! eslint-disable ember/template-no-invalid-interactive }}
    <div
      class="suggested-edit-full-post"
      ...attributes
      {{on "keydown" @review.handleShortcut}}
      {{this.setupView}}
    >
      <ol
        aria-label={{i18n
          "discourse_suggested_edits.review.full_post.changes_label"
        }}
        class="suggested-edit-full-post__gutter"
      >
        {{#each this.gutterItems key="index" as |item|}}
          <li>
            <button
              aria-current={{if item.isSelected "true"}}
              aria-label={{item.name}}
              class={{dConcatClass
                "suggested-edit-full-post__gutter-item"
                (if item.isSelected "is-selected")
                (if item.isHidden "--hidden-change")
                item.statusClass
              }}
              style={{item.style}}
              title={{item.label}}
              type="button"
              {{on "click" (fn @review.select item.index)}}
            >
              <span class="suggested-edit-badge">
                {{#if item.icon}}
                  {{dIcon item.icon}}
                {{else}}
                  {{item.number}}
                {{/if}}
              </span>
            </button>
          </li>
        {{/each}}
      </ol>

      <div
        aria-label={{i18n
          "discourse_suggested_edits.review.full_post.post_label"
        }}
        class="suggested-edit-full-post__content cooked"
        role="group"
        tabindex="-1"
        {{on "click" this.handleClick}}
        {{this.setupContent @html}}
        {{this.showItems @review.itemStates}}
      >
        {{trustHTML @html}}
      </div>
    </div>
  </template>
}
