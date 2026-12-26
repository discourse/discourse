import Component from "@glimmer/component";
import { service } from "@ember/service";
import { modifier } from "ember-modifier";
import { bind } from "discourse/lib/decorators";
import dOnResize from "discourse/ui-kit/modifiers/d-on-resize";

export default class HorizontalScrollSyncWrapper extends Component {
  @service siteSettings;

  scrollableElement;
  topHorizontalScrollBar;
  fakeScrollContent;
  intersectionObserver;
  lastScrollLeft = 0;

  setup = modifier((containerElement) => {
    // Always use the content wrapper as the scrollable element
    this.scrollableElement = containerElement.querySelector(
      ".horizontal-scroll-sync__content"
    );

    this.topHorizontalScrollBar = containerElement.querySelector(
      ".horizontal-scroll-sync__top-scroll"
    );
    this.fakeScrollContent = containerElement.querySelector(
      ".horizontal-scroll-sync__fake-content"
    );

    if (this.scrollableElement) {
      this.scrollableElement.addEventListener(
        "scroll",
        this.handleScrollableElementScroll,
        { passive: true }
      );
    }

    this.setupObserver();
    this.syncScrollWidth();

    return () => {
      if (this.scrollableElement) {
        this.scrollableElement.removeEventListener(
          "scroll",
          this.handleScrollableElementScroll
        );
      }
      this.cleanup();
    };
  });

  @bind
  syncScrollPosition(source, target) {
    const newScrollLeft = source.scrollLeft;

    // need to check if content position has actually changed
    // to avoid getting stuck in a loop on position sync
    if (Math.abs(newScrollLeft - this.lastScrollLeft) > 1) {
      this.lastScrollLeft = newScrollLeft;
      requestAnimationFrame(() => {
        target.scrollLeft = newScrollLeft;
      });
    }
  }

  @bind
  handleScrollableElementScroll() {
    this.syncScrollPosition(
      this.scrollableElement,
      this.topHorizontalScrollBar
    );
  }

  @bind
  handleTopScrollBarScroll() {
    this.syncScrollPosition(
      this.topHorizontalScrollBar,
      this.scrollableElement
    );
  }

  @bind
  setupObserver() {
    if (!this.scrollableElement || !this.fakeScrollContent) {
      return;
    }

    this.intersectionObserver = new IntersectionObserver(
      ([entry]) => {
        if (
          !this.siteSettings.admin_new_navigation &&
          entry.boundingClientRect.bottom < entry.rootBounds.height
        ) {
          // bottom is visible, hide the top scrollbar
          this.fakeScrollContent.style.height = "0";
        } else {
          this.syncScrollWidth();
        }
      },
      {
        root: null, // viewport
        threshold: 0,
      }
    );

    this.intersectionObserver.observe(this.scrollableElement);
  }

  @bind
  syncScrollWidth() {
    if (this.scrollableElement && this.fakeScrollContent) {
      this.fakeScrollContent.style.width = `${this.scrollableElement.scrollWidth}px`;
      // needs height to show the scrollbar
      this.fakeScrollContent.style.height = this.#needsTopScrollBar()
        ? "12px"
        : "0";
    }
  }

  @bind
  cleanup() {
    if (this.intersectionObserver) {
      this.intersectionObserver.disconnect();
      this.intersectionObserver = null;
    }
  }

  // With the new admin navigation, it takes no room when there's nothing to
  // scroll or the content's own scrollbar is in view. Measured on every sync:
  // content that loads after insert moves its bottom without the element
  // entering or leaving the viewport.
  #needsTopScrollBar() {
    if (!this.siteSettings.admin_new_navigation) {
      return true;
    }
    const { scrollWidth, clientWidth } = this.scrollableElement;
    const { bottom } = this.scrollableElement.getBoundingClientRect();
    return scrollWidth > clientWidth && bottom >= window.innerHeight;
  }

  <template>
    <div class="horizontal-scroll-sync__container" ...attributes {{this.setup}}>
      <div
        class="horizontal-scroll-sync__top-scroll"
        {{on "scroll" this.handleTopScrollBarScroll passive=true}}
      >
        <div class="horizontal-scroll-sync__fake-content"></div>
      </div>

      <div
        class="horizontal-scroll-sync__content"
        {{dOnResize this.syncScrollWidth}}
      >
        {{yield}}
      </div>
    </div>
  </template>
}
