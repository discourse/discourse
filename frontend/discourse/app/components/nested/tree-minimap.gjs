import Component from "@glimmer/component";
import { cached, tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { service } from "@ember/service";
import { trustHTML } from "@ember/template";
import { modifier } from "ember-modifier";
import {
  buildMinimapLayout,
  extractPostExcerpt,
  findMinimapItemAtY,
} from "discourse/lib/nested-minimap-layout";
import DButton from "discourse/ui-kit/d-button";
import dConcatClass from "discourse/ui-kit/helpers/d-concat-class";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import dPointerDrag from "discourse/ui-kit/modifiers/d-pointer-drag";
import { i18n } from "discourse-i18n";
import NestedFloatingActions from "./floating-actions.gjs";

const DESKTOP_TRACK_WIDTH = 148;
const DRAWER_TRACK_WIDTH = 140;
const MIN_TRACK_HEIGHT = 84;
const MAX_DESKTOP_TRACK_HEIGHT = 320;
const MAX_DRAWER_TRACK_HEIGHT = 280;
const MIN_LENS_HEIGHT = 12;
const VISIBLE_POST_CONTENT_SELECTOR = [
  ".nested-view__roots .nested-post:not(.nested-post--cloaked) > .nested-post__main > .nested-post__article[data-post-number]:not([hidden])",
  ".nested-view__roots .nested-post:not(.nested-post--cloaked) > .nested-post__main > .nested-post__collapsed-bar[data-post-number]",
  ".nested-view__roots .nested-post:not(.nested-post--cloaked) > .nested-post__main > .nested-post__placeholder[data-post-number]:not([hidden])",
].join(", ");

function prefersReducedMotion() {
  return (
    typeof window !== "undefined" &&
    window.matchMedia?.("(prefers-reduced-motion: reduce)")?.matches
  );
}

const MinimapSvg = <template>
  <svg
    aria-hidden="true"
    class="nested-minimap__svg"
    height={{@layout.contentHeight}}
    viewBox={{@viewBox}}
    width={{@trackWidth}}
  >
    {{#each @layout.rootBands as |band|}}
      {{#if
        (or
          (eq band.rootIndex @hoveredRootIndex)
          (eq band.rootIndex @activeRootIndex)
        )
      }}
        <rect
          class={{dConcatClass
            "nested-minimap__root-band"
            (if (eq band.rootIndex @hoveredRootIndex) "--hovered")
          }}
          height={{band.bandHeight}}
          rx="3"
          width={{@trackWidth}}
          x="0"
          y={{band.yStart}}
        />
      {{/if}}
      {{#if band.hasChildren}}
        <line
          class="nested-minimap__spine"
          x1={{band.spineX}}
          x2={{band.spineX}}
          y1={{band.spineYStart}}
          y2={{band.spineYEnd}}
        />
      {{/if}}
    {{/each}}

    {{#each @layout.items as |item|}}
      <rect
        class={{dConcatClass
          "nested-minimap__bar"
          (if item.isRoot "--root" "--child")
          (if item.isOP "--op")
          (if item.isPinned "--pinned")
          (if item.isCollapsed "--collapsed")
          (if (gt item.hiddenReplies 0) "--has-hidden")
          (if (eq item.postNumber @activePostNumber) "--active")
          (if (eq item.postNumber @hoveredPostNumber) "--hovered")
        }}
        data-minimap-post={{item.postNumber}}
        height={{item.height}}
        rx={{if item.isRoot "2" "1.5"}}
        width={{item.width}}
        x={{item.x}}
        y={{item.y}}
      />
      {{#if item.isOP}}
        <circle
          class="nested-minimap__dot --op"
          cx={{@layout.indicatorX}}
          cy={{item.centerY}}
          r="2.4"
        />
      {{else if item.isUnread}}
        <circle
          class="nested-minimap__dot --unread"
          cx={{@layout.indicatorX}}
          cy={{item.centerY}}
          r="2.2"
        />
      {{/if}}
    {{/each}}
  </svg>
</template>;

export default class NestedTreeMinimap extends Component {
  @service appEvents;
  @service composer;
  @service currentUser;
  @service header;
  @service siteSettings;

  @tracked treeVersion = 0;
  @tracked activeItem = null;
  @tracked atOp = true;
  @tracked hoveredItem = null;
  @tracked dragging = false;
  @tracked maxDesktopTrackHeight = MAX_DESKTOP_TRACK_HEIGHT;

  setupViewport = modifier((element) => {
    this.#viewportEl = element;
    this.#observeRootsResize();
    this.#scheduleViewportSync();
    return () => {
      if (this.#viewportEl === element) {
        this.#viewportEl = null;
      }
      this.#rootsResizeObserver?.disconnect();
      this.#rootsResizeObserver = null;
    };
  });
  setupMapGroup = modifier((element) => {
    this.#mapGroupEl = element;
    this.#applyPanOffset();
    return () => {
      if (this.#mapGroupEl === element) {
        this.#mapGroupEl = null;
      }
    };
  });
  setupLens = modifier((element) => {
    this.#lensEl = element;
    this.#scheduleViewportSync();
    return () => {
      if (this.#lensEl === element) {
        this.#lensEl = null;
      }
    };
  });
  setupTooltip = modifier((element) => {
    this.#tooltipEl = element;
    this.#applyTooltipPosition();
    return () => {
      if (this.#tooltipEl === element) {
        this.#tooltipEl = null;
      }
    };
  });
  #viewportEl = null;
  #mapGroupEl = null;
  #lensEl = null;
  #tooltipEl = null;
  #scrollFrame = null;
  #rootsResizeObserver = null;

  #treeChangeFrame = null;
  #contentOffsetY = 0;
  #tooltipY = 0;
  #lastReportedLabel = null;

  #onScroll = () => this.#scheduleViewportSync();

  #onResize = () => {
    this.#updateMaxTrackHeight();
    this.#scheduleViewportSync();
  };

  #onTreeChanged = () => {
    if (this.#treeChangeFrame) {
      return;
    }
    this.#treeChangeFrame = requestAnimationFrame(() => {
      this.#treeChangeFrame = null;
      if (!this.isDestroying) {
        this.treeVersion++;
        this.#scheduleViewportSync();
      }
    });
  };

  #onKeyDown = (event) => {
    if (event.key === "Escape" && this.args.drawerOpen) {
      event.preventDefault();
      this.args.onCloseDrawer?.();
    }
  };

  constructor() {
    super(...arguments);
    this.#updateMaxTrackHeight();
    window.addEventListener("scroll", this.#onScroll, { passive: true });
    window.addEventListener("resize", this.#onResize, { passive: true });
    window.addEventListener("keydown", this.#onKeyDown);
    this.appEvents.on("nested-replies:tree-changed", this, this.#onTreeChanged);
    this.appEvents.on("composer:resized", this, this.#onResize);
    this.#scheduleViewportSync();
  }

  willDestroy() {
    super.willDestroy(...arguments);
    window.removeEventListener("scroll", this.#onScroll);
    window.removeEventListener("resize", this.#onResize);
    window.removeEventListener("keydown", this.#onKeyDown);
    this.appEvents.off(
      "nested-replies:tree-changed",
      this,
      this.#onTreeChanged
    );
    this.appEvents.off("composer:resized", this, this.#onResize);
    cancelAnimationFrame(this.#scrollFrame);
    cancelAnimationFrame(this.#treeChangeFrame);
    this.#rootsResizeObserver?.disconnect();
    this.#rootsResizeObserver = null;
  }

  get isDrawer() {
    return Boolean(this.args.drawerMode);
  }

  get trackWidth() {
    return this.isDrawer ? DRAWER_TRACK_WIDTH : DESKTOP_TRACK_WIDTH;
  }

  @cached
  get layout() {
    // Establish reactive dependency on tree mutations (collapse/expand/load children).
    void this.treeVersion;
    return buildMinimapLayout({
      rootNodes: this.args.rootNodes || [],
      topic: this.args.topic,
      expansionState: this.args.expansionState,
      fetchedChildrenCache: this.args.fetchedChildrenCache,
      collapseFromDepth: this.args.collapseFromDepth,
      pinnedPostIds: this.args.pinnedPostIds,
      currentUserId: this.currentUser?.id ?? null,
      maxDepth: this.siteSettings.nested_replies_max_depth,
      trackWidth: this.trackWidth,
    });
  }

  get trackHeight() {
    const maxHeight = this.isDrawer
      ? MAX_DRAWER_TRACK_HEIGHT
      : this.maxDesktopTrackHeight;
    return Math.min(
      maxHeight,
      Math.max(MIN_TRACK_HEIGHT, this.layout.contentHeight)
    );
  }

  get viewportStyle() {
    return trustHTML(`height: ${this.trackHeight}px;`);
  }

  get svgViewBox() {
    return `0 0 ${this.trackWidth} ${this.layout.contentHeight}`;
  }

  get totalRoots() {
    const loaded = this.layout.rootCount;
    const reported = this.args.totalRootCount || 0;
    return Math.max(loaded, reported);
  }

  get unloadedRootCount() {
    if (!this.args.hasMoreRoots) {
      return 0;
    }
    return Math.max(0, this.totalRoots - this.layout.rootCount);
  }

  get moreThreadsLabel() {
    if (this.unloadedRootCount > 0) {
      return i18n("nested_replies.minimap.more_threads", {
        count: this.unloadedRootCount,
      });
    }
    return i18n("nested_replies.minimap.more_threads_generic");
  }

  get currentRootIndex() {
    if (this.atOp || !this.activeItem) {
      return 0;
    }
    return this.activeItem.rootIndex;
  }

  get positionLabel() {
    if (this.args.contextMode) {
      return i18n("nested_replies.minimap.context_branch");
    }
    if (this.atOp || !this.activeItem) {
      return i18n("nested_replies.minimap.op");
    }
    const current = this.activeItem.rootIndex + 1;
    const total = this.totalRoots;
    if (this.args.hasMoreRoots && total <= this.layout.rootCount) {
      return i18n("nested_replies.minimap.thread_position_more", {
        current,
        total,
      });
    }
    return i18n("nested_replies.minimap.thread_position", {
      current,
      total,
    });
  }

  get ariaValueText() {
    if (this.atOp || !this.activeItem) {
      return i18n("nested_replies.minimap.aria_value_op");
    }
    const params = {
      current: this.activeItem.rootIndex + 1,
      total: this.totalRoots,
      username: this.activeItem.post.username,
      depth: this.activeItem.depth,
    };
    return this.activeItem.depth > 0
      ? i18n("nested_replies.minimap.aria_value_depth", params)
      : i18n("nested_replies.minimap.aria_value", params);
  }

  get previewItem() {
    return (
      this.hoveredItem ||
      (this.isDrawer ? this.activeItem || this.layout.items[0] : null)
    );
  }

  get previewExcerpt() {
    return extractPostExcerpt(
      this.previewItem?.post,
      this.isDrawer ? 160 : 110
    );
  }

  get previewLocationLabel() {
    const item = this.previewItem;
    if (!item) {
      return "";
    }
    const thread = i18n("nested_replies.minimap.thread_label", {
      index: item.rootIndex + 1,
    });
    if (item.depth > 0) {
      const depth = i18n("nested_replies.minimap.depth_label", {
        depth: item.depth,
      });
      return `${thread} · ${depth}`;
    }
    return thread;
  }

  get previewRepliesLabel() {
    const count = this.previewItem?.totalDescendants || 0;
    if (count <= 0) {
      return null;
    }
    return i18n("nested_replies.minimap.replies_count", { count });
  }

  get previewLikesLabel() {
    const count = this.previewItem?.likeCount || 0;
    if (count <= 0) {
      return null;
    }
    return i18n("nested_replies.minimap.likes_count", { count });
  }

  get previewHiddenLabel() {
    const count = this.previewItem?.hiddenReplies || 0;
    if (count <= 0) {
      return null;
    }
    return i18n("nested_replies.minimap.hidden_replies", { count });
  }

  get hoveredRootIndex() {
    return this.hoveredItem?.rootIndex ?? null;
  }

  get activeRootIndex() {
    return this.atOp ? null : (this.activeItem?.rootIndex ?? null);
  }

  get canStepPrev() {
    return !this.atOp && this.layout.rootCount > 0;
  }

  get canStepNext() {
    if (this.layout.rootCount === 0) {
      return false;
    }
    if (this.atOp) {
      return true;
    }
    return (
      this.currentRootIndex < this.layout.rootCount - 1 ||
      Boolean(this.args.hasMoreRoots)
    );
  }

  @action
  jumpToOp() {
    window.scrollTo({
      top: 0,
      behavior: prefersReducedMotion() ? "auto" : "smooth",
    });
    if (this.isDrawer) {
      this.args.onCloseDrawer?.();
    }
  }

  @action
  jumpToEnd() {
    const lastItem = this.layout.items[this.layout.items.length - 1];
    if (lastItem) {
      this.args.onJumpToPost?.(lastItem.postNumber);
    } else {
      window.scrollTo({
        top: document.documentElement.scrollHeight,
        behavior: prefersReducedMotion() ? "auto" : "smooth",
      });
    }
    if (this.isDrawer) {
      this.args.onCloseDrawer?.();
    }
  }

  @action
  stepPrevRoot() {
    const bands = this.layout.rootBands;
    if (!bands.length || this.atOp) {
      return;
    }

    if (this.activeItem && this.activeItem.depth > 0) {
      this.args.onJumpToPost?.(this.activeItem.rootPostNumber);
    } else if (this.currentRootIndex > 0) {
      const prevBand = bands[this.currentRootIndex - 1];
      this.args.onJumpToPost?.(prevBand.rootPostNumber);
    } else {
      this.jumpToOp();
      return;
    }

    if (this.isDrawer) {
      this.args.onCloseDrawer?.();
    }
  }

  @action
  async stepNextRoot() {
    const bands = this.layout.rootBands;
    if (!bands.length) {
      return;
    }

    if (this.atOp) {
      this.args.onJumpToPost?.(bands[0].rootPostNumber);
      if (this.isDrawer) {
        this.args.onCloseDrawer?.();
      }
      return;
    }

    const nextIdx = this.currentRootIndex + 1;
    if (nextIdx < bands.length) {
      this.args.onJumpToPost?.(bands[nextIdx].rootPostNumber);
      if (this.isDrawer) {
        this.args.onCloseDrawer?.();
      }
      return;
    }

    if (this.args.hasMoreRoots && this.args.loadMoreRoots) {
      const prevCount = bands.length;
      await this.args.loadMoreRoots();
      const updatedBands = this.layout.rootBands;
      if (updatedBands.length > prevCount) {
        this.args.onJumpToPost?.(updatedBands[prevCount].rootPostNumber);
      }
      if (this.isDrawer) {
        this.args.onCloseDrawer?.();
      }
    }
  }

  @action
  loadMoreRoots() {
    return this.args.loadMoreRoots?.();
  }

  @action
  closeDrawer() {
    return this.args.onCloseDrawer?.();
  }

  @action
  jumpToPreviewItem() {
    if (!this.previewItem) {
      return;
    }
    this.args.onJumpToPost?.(this.previewItem.postNumber);
    if (this.isDrawer) {
      this.args.onCloseDrawer?.();
    }
  }

  @action
  handlePointerMove(event) {
    if (this.dragging) {
      return;
    }
    this.#updateHoverFromClientY(event.clientY);
  }

  @action
  handlePointerLeave() {
    if (!this.dragging) {
      this.hoveredItem = null;
    }
  }

  @action
  handleDragStart(event) {
    if (!this.layout.items.length || !this.#viewportEl) {
      return false;
    }
    this.dragging = true;
    this.#updateHoverFromClientY(event.clientY);
    return true;
  }

  @action
  handleDragMove(event) {
    const item = this.#updateHoverFromClientY(event.clientY);
    if (!item) {
      return;
    }

    this.#positionLensAroundItem(item);

    if (!this.isDrawer) {
      this.#scrollPageToItem(item, { instant: true });
    }
  }

  @action
  handleDragEnd(event) {
    const item =
      this.#updateHoverFromClientY(event.clientY) || this.hoveredItem;
    this.dragging = false;

    if (item) {
      this.args.onJumpToPost?.(item.postNumber);
      if (this.isDrawer) {
        this.args.onCloseDrawer?.();
      }
    }

    if (!this.isDrawer) {
      this.#scheduleViewportSync();
    }
  }

  @action
  handleDragCancel() {
    this.dragging = false;
    this.hoveredItem = null;
    this.#scheduleViewportSync();
  }

  @action
  handleTrackKeyDown(event) {
    const items = this.layout.items;
    if (!items.length) {
      return;
    }

    switch (event.key) {
      case "ArrowDown": {
        event.preventDefault();
        const nextIdx = this.atOp
          ? 0
          : Math.min(items.length - 1, (this.activeItem?.index ?? -1) + 1);
        this.args.onJumpToPost?.(items[nextIdx].postNumber);
        break;
      }
      case "ArrowUp": {
        event.preventDefault();
        const curIdx = this.activeItem?.index ?? 0;
        if (curIdx <= 0) {
          this.jumpToOp();
        } else {
          this.args.onJumpToPost?.(items[curIdx - 1].postNumber);
        }
        break;
      }
      case "PageDown":
        event.preventDefault();
        this.stepNextRoot();
        break;
      case "PageUp":
        event.preventDefault();
        this.stepPrevRoot();
        break;
      case "Home":
        event.preventDefault();
        this.jumpToOp();
        break;
      case "End":
        event.preventDefault();
        this.jumpToEnd();
        break;
    }
  }

  @action
  handleBackdropClick(event) {
    if (event.target === event.currentTarget) {
      this.args.onCloseDrawer?.();
    }
  }

  #updateMaxTrackHeight() {
    const headerHeight = this.header.headerOffset || 60;
    const composerHeight = this.composer.visible
      ? document.getElementById("reply-control")?.offsetHeight || 0
      : 0;
    const available = window.innerHeight - headerHeight - composerHeight - 230;
    this.maxDesktopTrackHeight = Math.max(
      MIN_TRACK_HEIGHT,
      Math.min(MAX_DESKTOP_TRACK_HEIGHT, available)
    );
  }

  #updateHoverFromClientY(clientY) {
    if (!this.#viewportEl || !this.layout.items.length) {
      return null;
    }
    const rect = this.#viewportEl.getBoundingClientRect();
    const localY = Math.max(0, Math.min(rect.height, clientY - rect.top));
    const contentY = localY + this.#contentOffsetY;
    const item = findMinimapItemAtY(this.layout.items, contentY);
    this.hoveredItem = item;
    this.#tooltipY = localY;
    this.#applyTooltipPosition();
    return item;
  }

  #applyTooltipPosition() {
    if (!this.#tooltipEl) {
      return;
    }
    const clamped = Math.max(
      0,
      Math.min(Math.max(0, this.trackHeight - 64), this.#tooltipY - 24)
    );
    this.#tooltipEl.style.transform = `translateY(${clamped}px)`;
  }

  #applyPanOffset() {
    if (this.#mapGroupEl) {
      this.#mapGroupEl.style.transform = `translateY(${-this.#contentOffsetY}px)`;
    }
  }

  #positionLensAroundItem(item) {
    if (!this.#lensEl) {
      return;
    }
    const contentHeight = this.layout.contentHeight;
    const trackHeight = this.trackHeight;
    const lensHeight = Math.min(
      trackHeight,
      Math.max(MIN_LENS_HEIGHT, Math.round(trackHeight * 0.18))
    );
    const maxOffset = Math.max(0, contentHeight - trackHeight);
    const centerProgress =
      contentHeight > 0 ? item.y / Math.max(1, contentHeight) : 0;

    this.#contentOffsetY = maxOffset * Math.max(0, Math.min(1, centerProgress));
    this.#applyPanOffset();

    const lensTop = Math.max(
      0,
      Math.min(
        trackHeight - lensHeight,
        item.y - lensHeight / 2 - this.#contentOffsetY
      )
    );
    this.#lensEl.style.opacity = "1";
    this.#lensEl.style.transform = `translateY(${lensTop}px)`;
    this.#lensEl.style.height = `${lensHeight}px`;
  }

  #observeRootsResize() {
    this.#rootsResizeObserver?.disconnect();
    this.#rootsResizeObserver = null;
    const rootsEl = document.querySelector(".nested-view__roots");
    if (!rootsEl || typeof ResizeObserver === "undefined") {
      return;
    }
    this.#rootsResizeObserver = new ResizeObserver(() => {
      this.#scheduleViewportSync();
    });
    this.#rootsResizeObserver.observe(rootsEl);
  }

  #scrollPageToItem(item, { instant = false } = {}) {
    const rootsEl = document.querySelector(".nested-view__roots");
    if (!rootsEl) {
      return;
    }

    const controls = document.querySelector(
      ".nested-view:not(.nested-context-view) > .nested-view__controls"
    );
    const anchorOffset =
      (this.header.headerOffset || 0) + (controls?.offsetHeight || 0) + 12;

    const exact = document.querySelector(
      `.nested-view__roots [data-post-number="${item.postNumber}"]`
    );
    if (exact && !exact.closest("[hidden]")) {
      const rect = exact.getBoundingClientRect();
      window.scrollTo({
        top: Math.max(0, window.scrollY + rect.top - anchorOffset),
        behavior: instant || prefersReducedMotion() ? "auto" : "smooth",
      });
      return;
    }

    const rootsRect = rootsEl.getBoundingClientRect();
    const rootsTop = window.scrollY + rootsRect.top;
    const targetTop =
      rootsTop +
      (item.normStart || 0) * Math.max(0, rootsRect.height) -
      anchorOffset;
    window.scrollTo({
      top: Math.max(0, targetTop),
      behavior: instant || prefersReducedMotion() ? "auto" : "smooth",
    });
  }

  #scheduleViewportSync() {
    if (this.#scrollFrame || this.dragging) {
      return;
    }
    this.#scrollFrame = requestAnimationFrame(() => {
      this.#scrollFrame = null;
      if (!this.isDestroying && !this.dragging) {
        this.#syncViewport();
      }
    });
  }

  #syncViewport() {
    const { items, postNumberToIndex, contentHeight } = this.layout;
    if (!items.length) {
      return;
    }

    const trackHeight = this.trackHeight;
    const rootsEl = document.querySelector(".nested-view__roots");
    const controls = document.querySelector(
      ".nested-view:not(.nested-context-view) > .nested-view__controls"
    );
    const viewportTop =
      (this.header.headerOffset || 0) + (controls?.offsetHeight || 0);
    const viewportBottom = window.innerHeight;
    const anchorY = viewportTop + 16;

    const rootsRect = rootsEl?.getBoundingClientRect();
    const viewingOp =
      rootsRect && rootsRect.top > anchorY + 48 && window.scrollY < 260;

    let minIdx = Infinity;
    let maxIdx = -1;
    let anchorItem = null;
    let bestAnchorDistance = Infinity;

    // Measure each uncloaked post's OWN content element (article, collapsed bar,
    // or placeholder) rather than the outer `.nested-post` wrapper, which also
    // encloses all of a post's descendants.
    const ownElements = document.querySelectorAll(
      VISIBLE_POST_CONTENT_SELECTOR
    );
    for (const element of ownElements) {
      const postNumber = Number(element.dataset.postNumber);
      const idx = postNumberToIndex.get(postNumber);
      if (idx === undefined) {
        continue;
      }

      const rect = element.getBoundingClientRect();
      if (
        rect.height <= 0 ||
        rect.bottom <= viewportTop + 8 ||
        rect.top >= viewportBottom - 8
      ) {
        continue;
      }

      if (idx < minIdx) {
        minIdx = idx;
      }
      if (idx > maxIdx) {
        maxIdx = idx;
      }

      const dist =
        rect.top <= anchorY && rect.bottom >= anchorY
          ? 0
          : Math.abs(rect.top - anchorY);
      if (dist < bestAnchorDistance) {
        bestAnchorDistance = dist;
        anchorItem = items[idx];
      }
    }

    // Fallback to scroll ratio only if `.nested-view__roots` is actually in view
    // (e.g. during a fast jump before cloaked nodes uncloak). Do not fabricate a
    // selection when a tall OP covers the entire viewport above the roots.
    const rootsInViewport =
      rootsRect &&
      rootsRect.height > 0 &&
      rootsRect.top < viewportBottom - 8 &&
      rootsRect.bottom > viewportTop + 8;

    if (minIdx === Infinity && rootsInViewport) {
      const ratioTop = Math.max(
        0,
        Math.min(1, (viewportTop - rootsRect.top) / rootsRect.height)
      );
      const ratioBottom = Math.max(
        ratioTop,
        Math.min(1, (viewportBottom - rootsRect.top) / rootsRect.height)
      );
      const startItem = findMinimapItemAtY(items, ratioTop * contentHeight);
      const endItem = findMinimapItemAtY(items, ratioBottom * contentHeight);
      if (startItem) {
        minIdx = startItem.index;
        anchorItem = startItem;
      }
      if (endItem) {
        maxIdx = endItem.index;
      }
    }

    if (viewingOp) {
      if (!this.atOp) {
        this.atOp = true;
      }
      if (this.activeItem !== null) {
        this.activeItem = null;
      }
    } else if (anchorItem) {
      if (this.atOp) {
        this.atOp = false;
      }
      if (this.activeItem?.postNumber !== anchorItem.postNumber) {
        this.activeItem = anchorItem;
      }
    }

    const nextLabel = this.positionLabel;
    if (nextLabel !== this.#lastReportedLabel) {
      this.#lastReportedLabel = nextLabel;
      this.args.onPositionChange?.(nextLabel);
    }

    const hasVisibleRange = minIdx <= maxIdx && items[minIdx] && items[maxIdx];

    if (!hasVisibleRange) {
      this.#contentOffsetY = 0;
      this.#applyPanOffset();
      if (this.#lensEl) {
        this.#lensEl.style.opacity = "0";
      }
      return;
    }

    const first = items[minIdx];
    const last = items[maxIdx];
    const rawTop = Math.max(0, first.y - 3);
    const rawBottom = Math.min(contentHeight, last.y + last.height + 3);
    const rawHeight = Math.max(MIN_LENS_HEIGHT, rawBottom - rawTop);

    const lensHeight = Math.min(trackHeight, rawHeight);
    const maxOffset = Math.max(0, contentHeight - trackHeight);
    if (maxOffset > 0) {
      const denom = Math.max(1, contentHeight - lensHeight);
      const progress = Math.max(0, Math.min(1, rawTop / denom));
      this.#contentOffsetY = progress * maxOffset;
    } else {
      this.#contentOffsetY = 0;
    }

    this.#applyPanOffset();

    if (this.#lensEl) {
      const lensTop = Math.max(
        0,
        Math.min(trackHeight - lensHeight, rawTop - this.#contentOffsetY)
      );
      this.#lensEl.style.opacity = "1";
      this.#lensEl.style.transform = `translateY(${lensTop}px)`;
      this.#lensEl.style.height = `${lensHeight}px`;
    }
  }

  <template>
    {{#if this.isDrawer}}
      {{#if @drawerOpen}}
        {{! eslint-disable-next-line ember/template-no-invalid-interactive }}
        <div
          class="nested-minimap-drawer-backdrop"
          {{on "click" this.handleBackdropClick}}
        >
          <div
            aria-label={{i18n "nested_replies.minimap.aria_label"}}
            aria-modal="true"
            class="nested-minimap-drawer"
            role="dialog"
          >
            <div class="nested-minimap-drawer__header">
              <div class="nested-minimap-drawer__title-group">
                <span class="nested-minimap-drawer__title">{{i18n
                    "nested_replies.minimap.drawer_title"
                  }}</span>
                <span
                  class="nested-minimap-drawer__counter"
                >{{this.positionLabel}}</span>
              </div>
              <DButton
                class="btn-flat nested-minimap-drawer__close"
                @action={{this.closeDrawer}}
                @ariaLabel="nested_replies.minimap.close_drawer"
                @icon="xmark"
              />
            </div>

            <div class="nested-minimap-drawer__body">
              <div class="nested-minimap-drawer__preview">
                <div class="nested-minimap-drawer__quick-actions">
                  <DButton
                    class="btn-default btn-small"
                    @action={{this.jumpToOp}}
                    @icon="angles-up"
                    @label="nested_replies.minimap.op"
                  />
                  <DButton
                    class="btn-default btn-small"
                    @action={{this.stepNextRoot}}
                    @disabled={{not this.canStepNext}}
                    @icon="chevron-down"
                    @title="nested_replies.minimap.next_thread"
                  />
                  <DButton
                    class="btn-default btn-small"
                    @action={{this.jumpToEnd}}
                    @icon="angles-down"
                    @label="nested_replies.minimap.bottom"
                  />
                </div>

                {{#if this.previewItem}}
                  <button
                    class="nested-minimap-drawer__preview-card"
                    type="button"
                    {{on "click" this.jumpToPreviewItem}}
                  >
                    <div class="nested-minimap-tooltip__header">
                      <span
                        class="nested-minimap-tooltip__author"
                      >@{{this.previewItem.post.username}}</span>
                      {{#if this.previewItem.isOP}}
                        <span class="nested-minimap-tooltip__badge --op">{{i18n
                            "nested_replies.minimap.op"
                          }}</span>
                      {{/if}}
                      {{#if this.previewItem.isPinned}}
                        <span
                          class="nested-minimap-tooltip__badge --pinned"
                        >{{i18n "nested_replies.minimap.pinned"}}</span>
                      {{/if}}
                    </div>
                    <div
                      class="nested-minimap-tooltip__location"
                    >{{this.previewLocationLabel}}</div>
                    {{#if this.previewExcerpt}}
                      <p
                        class="nested-minimap-tooltip__excerpt"
                      >{{this.previewExcerpt}}</p>
                    {{/if}}
                    <div class="nested-minimap-tooltip__stats">
                      {{#if this.previewRepliesLabel}}
                        <span>{{this.previewRepliesLabel}}</span>
                      {{/if}}
                      {{#if this.previewLikesLabel}}
                        <span>{{this.previewLikesLabel}}</span>
                      {{/if}}
                      {{#if this.previewHiddenLabel}}
                        <span
                          class="nested-minimap-tooltip__hidden"
                        >{{this.previewHiddenLabel}}</span>
                      {{/if}}
                    </div>
                  </button>
                {{/if}}
              </div>

              <div class="nested-minimap-drawer__map-column">
                <div
                  aria-label={{i18n "nested_replies.minimap.aria_label"}}
                  aria-orientation="vertical"
                  aria-valuemax={{this.totalRoots}}
                  aria-valuemin="0"
                  aria-valuenow={{this.currentRootIndex}}
                  aria-valuetext={{this.ariaValueText}}
                  class={{dConcatClass
                    "nested-minimap__viewport"
                    (if this.dragging "--dragging")
                  }}
                  role="slider"
                  style={{this.viewportStyle}}
                  tabindex="0"
                  {{this.setupViewport}}
                  {{on "keydown" this.handleTrackKeyDown}}
                  {{dPointerDrag
                    onDragStart=this.handleDragStart
                    onDrag=this.handleDragMove
                    onDragEnd=this.handleDragEnd
                    onDragCancel=this.handleDragCancel
                    touchAction="none"
                  }}
                >
                  <div class="nested-minimap__pan" {{this.setupMapGroup}}>
                    <MinimapSvg
                      @activePostNumber={{this.activeItem.postNumber}}
                      @activeRootIndex={{this.activeRootIndex}}
                      @hoveredPostNumber={{this.hoveredItem.postNumber}}
                      @hoveredRootIndex={{this.hoveredRootIndex}}
                      @layout={{this.layout}}
                      @trackWidth={{this.trackWidth}}
                      @viewBox={{this.svgViewBox}}
                    />
                  </div>
                  <div
                    aria-hidden="true"
                    class="nested-minimap__lens"
                    {{this.setupLens}}
                  ></div>
                </div>

                {{#if @hasMoreRoots}}
                  <DButton
                    class="btn-flat btn-small nested-minimap__more-btn"
                    @action={{this.loadMoreRoots}}
                    @disabled={{@loadingMore}}
                    @translatedLabel={{this.moreThreadsLabel}}
                  />
                {{/if}}
              </div>
            </div>
          </div>
        </div>
      {{/if}}
    {{else}}
      <aside
        aria-label={{i18n "nested_replies.minimap.aria_label"}}
        class="nested-minimap-rail"
      >
        <div class="nested-minimap-rail__header">
          <button
            class={{dConcatClass
              "btn-flat nested-minimap__endpoint"
              (if this.atOp "--at-endpoint")
            }}
            title={{i18n "nested_replies.minimap.top"}}
            type="button"
            {{on "click" this.jumpToOp}}
          >
            {{dIcon "angles-up"}}
            <span>{{i18n "nested_replies.minimap.op"}}</span>
          </button>

          <div class="nested-minimap-rail__status">
            <span class="nested-minimap__counter">{{this.positionLabel}}</span>
          </div>
        </div>

        <div class="nested-minimap__stage">
          <div
            aria-label={{i18n "nested_replies.minimap.aria_label"}}
            aria-orientation="vertical"
            aria-valuemax={{this.totalRoots}}
            aria-valuemin="0"
            aria-valuenow={{this.currentRootIndex}}
            aria-valuetext={{this.ariaValueText}}
            class={{dConcatClass
              "nested-minimap__viewport"
              (if this.dragging "--dragging")
            }}
            role="slider"
            style={{this.viewportStyle}}
            tabindex="0"
            {{this.setupViewport}}
            {{on "pointermove" this.handlePointerMove}}
            {{on "pointerleave" this.handlePointerLeave}}
            {{on "keydown" this.handleTrackKeyDown}}
            {{dPointerDrag
              onDragStart=this.handleDragStart
              onDrag=this.handleDragMove
              onDragEnd=this.handleDragEnd
              onDragCancel=this.handleDragCancel
              touchAction="none"
            }}
          >
            <div class="nested-minimap__pan" {{this.setupMapGroup}}>
              <MinimapSvg
                @activePostNumber={{this.activeItem.postNumber}}
                @activeRootIndex={{this.activeRootIndex}}
                @hoveredPostNumber={{this.hoveredItem.postNumber}}
                @hoveredRootIndex={{this.hoveredRootIndex}}
                @layout={{this.layout}}
                @trackWidth={{this.trackWidth}}
                @viewBox={{this.svgViewBox}}
              />
            </div>

            <div
              aria-hidden="true"
              class="nested-minimap__lens"
              {{this.setupLens}}
            ></div>
          </div>

          {{#if this.hoveredItem}}
            <div
              class="nested-minimap-tooltip"
              role="tooltip"
              {{this.setupTooltip}}
            >
              <div class="nested-minimap-tooltip__header">
                <span
                  class="nested-minimap-tooltip__author"
                >@{{this.hoveredItem.post.username}}</span>
                {{#if this.hoveredItem.isOP}}
                  <span class="nested-minimap-tooltip__badge --op">{{i18n
                      "nested_replies.minimap.op"
                    }}</span>
                {{/if}}
                {{#if this.hoveredItem.isPinned}}
                  <span class="nested-minimap-tooltip__badge --pinned">{{i18n
                      "nested_replies.minimap.pinned"
                    }}</span>
                {{/if}}
                {{#if this.hoveredItem.isCollapsed}}
                  <span class="nested-minimap-tooltip__badge">{{i18n
                      "nested_replies.minimap.collapsed"
                    }}</span>
                {{/if}}
              </div>
              <div
                class="nested-minimap-tooltip__location"
              >{{this.previewLocationLabel}}</div>
              {{#if this.previewExcerpt}}
                <p
                  class="nested-minimap-tooltip__excerpt"
                >{{this.previewExcerpt}}</p>
              {{/if}}
              {{#if
                (or
                  this.previewRepliesLabel
                  this.previewLikesLabel
                  this.previewHiddenLabel
                )
              }}
                <div class="nested-minimap-tooltip__stats">
                  {{#if this.previewRepliesLabel}}
                    <span>{{this.previewRepliesLabel}}</span>
                  {{/if}}
                  {{#if this.previewLikesLabel}}
                    <span>{{this.previewLikesLabel}}</span>
                  {{/if}}
                  {{#if this.previewHiddenLabel}}
                    <span
                      class="nested-minimap-tooltip__hidden"
                    >{{this.previewHiddenLabel}}</span>
                  {{/if}}
                </div>
              {{/if}}
            </div>
          {{/if}}
        </div>

        {{#if @hasMoreRoots}}
          <button
            class="btn-flat nested-minimap__more-btn"
            disabled={{@loadingMore}}
            type="button"
            {{on "click" this.loadMoreRoots}}
          >
            {{#if @loadingMore}}
              {{dIcon "spinner" class="fa-spin"}}
            {{/if}}
            <span>{{this.moreThreadsLabel}}</span>
          </button>
        {{/if}}

        <div class="nested-minimap-rail__nav">
          <div class="nested-minimap-rail__stepper">
            <button
              aria-label={{i18n "nested_replies.minimap.prev_thread"}}
              class="btn-flat nested-minimap__step-btn"
              disabled={{not this.canStepPrev}}
              title={{i18n "nested_replies.minimap.prev_thread"}}
              type="button"
              {{on "click" this.stepPrevRoot}}
            >
              {{dIcon "chevron-up"}}
            </button>
            <button
              aria-label={{i18n "nested_replies.minimap.next_thread"}}
              class="btn-flat nested-minimap__step-btn"
              disabled={{not this.canStepNext}}
              title={{i18n "nested_replies.minimap.next_thread"}}
              type="button"
              {{on "click" this.stepNextRoot}}
            >
              {{dIcon "chevron-down"}}
            </button>
          </div>

          <button
            class="btn-flat nested-minimap__endpoint"
            title={{i18n "nested_replies.minimap.bottom_title"}}
            type="button"
            {{on "click" this.jumpToEnd}}
          >
            <span>{{i18n "nested_replies.minimap.bottom"}}</span>
            {{dIcon "angles-down"}}
          </button>
        </div>

        <div class="nested-minimap-rail__actions">
          <NestedFloatingActions
            @inline={{true}}
            @replyAction={{@replyAction}}
            @topic={{@topic}}
          />
        </div>
      </aside>
    {{/if}}
  </template>
}
