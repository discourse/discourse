import Component from "@glimmer/component";
import { cached, tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { getOwner } from "@ember/owner";
import { service } from "@ember/service";
import { trustHTML } from "@ember/template";
import { modifier } from "ember-modifier";
import PluginOutlet from "discourse/components/plugin-outlet";
import TopicAdminMenu from "discourse/components/topic-admin-menu";
import TopicContentLanguagePreferences from "discourse/components/topic-content-language-preferences";
import lazyHash from "discourse/helpers/lazy-hash";
import {
  buildMinimapLayout,
  extractPostExcerpt,
  findMinimapItemAtY,
  NESTED_READING_OFFSET,
} from "discourse/lib/nested-minimap-layout";
import { prefersReducedMotion } from "discourse/lib/utilities";
import TopicNotificationsButton from "discourse/select-kit/components/topic-notifications-button";
import DButton from "discourse/ui-kit/d-button";
import dConcatClass from "discourse/ui-kit/helpers/d-concat-class";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import dPointerDrag from "discourse/ui-kit/modifiers/d-pointer-drag";
import dTrapTab from "discourse/ui-kit/modifiers/d-trap-tab";
import { i18n } from "discourse-i18n";
import NestedSortSelector from "./sort-selector.gjs";
import NestedViewToggle from "./view-toggle.gjs";

const DESKTOP_TRACK_WIDTH = 72;
const DRAWER_TRACK_WIDTH = 84;
const MIN_TRACK_HEIGHT = 64;
const MAX_DESKTOP_TRACK_HEIGHT = 320;
const MAX_DRAWER_TRACK_HEIGHT = 280;
const WAVE_RADIUS = 2;
const WAVE_MAX_BOOST_PX = 20;
const VIEWPORT_BOOST_PX = 5;
const END_OF_REPLIES_OVERSCROLL_PX = 64;

const VISIBLE_POST_CONTENT_SELECTOR = [
  ".nested-view__roots .nested-post:not(.nested-post--cloaked) > .nested-post__main > .nested-post__article[data-post-number]:not([hidden])",
  ".nested-view__roots .nested-post:not(.nested-post--cloaked) > .nested-post__main > .nested-post__collapsed-bar[data-post-number]",
  ".nested-view__roots .nested-post:not(.nested-post--cloaked) > .nested-post__main > .nested-post__placeholder[data-post-number]:not([hidden])",
].join(", ");

function setsEqual(a, b) {
  if (a.size !== b.size) {
    return false;
  }
  for (const val of a) {
    if (!b.has(val)) {
      return false;
    }
  }
  return true;
}

const MinimapTicks = <template>
  <svg
    aria-hidden="true"
    class="nested-minimap__svg"
    height={{@contentHeight}}
    viewBox={{@viewBox}}
    width={{@trackWidth}}
  >
    {{#each @items as |item|}}
      <rect
        class={{dConcatClass
          "nested-minimap__bar"
          (if item.isRoot "--root" "--child")
          (if item.isOP "--op")
          (if item.isPinned "--pinned")
          (if item.isUnread "--unread")
          (if item.isCollapsed "--collapsed")
          (if item.isInViewport "--in-viewport")
          (if item.isActive "--active")
          (if item.isHovered "--hovered")
          (if item.isWaveNeighbor "--wave")
        }}
        data-minimap-post={{item.postNumber}}
        height={{item.renderHeight}}
        rx={{item.renderRadius}}
        width={{item.renderWidth}}
        x={{item.renderX}}
        y={{item.renderY}}
      />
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
  @tracked activePostNumber = null;
  @tracked atOp = true;
  @tracked hoveredItem = null;
  @tracked dragging = false;
  @tracked maxDesktopTrackHeight = MAX_DESKTOP_TRACK_HEIGHT;
  @tracked inViewportPostNumbers = new Set();

  topicController = getOwner(this).lookup("controller:topic");
  topicRoute = getOwner(this).lookup("route:topic");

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

  // Captures the trigger before the trap moves focus into the drawer.
  restoreFocusOnClose = modifier(() => {
    const previouslyFocused = document.activeElement;
    return () => {
      if (previouslyFocused?.isConnected) {
        previouslyFocused.focus({ preventScroll: true });
      }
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

  // Resolved from the layout so a rebuild (e.g. prepended roots) never leaves stale indexes.
  get activeItem() {
    const { items, postNumberToIndex } = this.layout;
    return items[postNumberToIndex.get(this.activePostNumber)] ?? null;
  }

  get isDrawer() {
    return Boolean(this.args.drawerMode);
  }

  get trackWidth() {
    return this.isDrawer ? DRAWER_TRACK_WIDTH : DESKTOP_TRACK_WIDTH;
  }

  @cached
  get layout() {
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

  @cached
  get renderedItems() {
    const items = this.layout.items;
    const hoveredIdx = this.hoveredItem?.index ?? null;
    const inView = this.inViewportPostNumbers;
    const activePostNumber = this.atOp ? null : this.activeItem?.postNumber;
    const { rightEdge, maxBarWidth } = this.layout;

    return items.map((item, idx) => {
      const isInViewport = inView.has(item.postNumber);
      const isActive = item.postNumber === activePostNumber;
      const isHovered = idx === hoveredIdx;

      let wave = 0;
      if (hoveredIdx !== null) {
        const dist = Math.abs(idx - hoveredIdx);
        if (dist <= WAVE_RADIUS) {
          wave = Math.cos((dist / (WAVE_RADIUS + 1)) * (Math.PI / 2)) ** 1.6;
        }
      }

      const viewportBoost = isInViewport ? VIEWPORT_BOOST_PX : 0;
      const waveBoost = wave > 0 ? Math.round(wave * WAVE_MAX_BOOST_PX) : 0;
      const renderWidth = Math.min(
        maxBarWidth,
        item.width + Math.max(viewportBoost, waveBoost)
      );
      const renderX = rightEdge - renderWidth;
      const renderHeight = isHovered
        ? item.height + 0.75
        : isInViewport || wave > 0.45
          ? item.height + 0.35
          : item.height;
      const renderY = item.centerY - renderHeight / 2;

      return {
        ...item,
        renderX,
        renderWidth,
        renderHeight,
        renderY,
        renderRadius: renderHeight / 2,
        isInViewport,
        isActive,
        isHovered,
        isWaveNeighbor: !isHovered && wave > 0.15,
      };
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
      this.isDrawer ? 160 : 135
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

  get canCreatePost() {
    return this.args.topic?.details?.can_create_post;
  }

  get showReplyButton() {
    return !this.currentUser || this.canCreatePost;
  }

  get showSortControl() {
    return Boolean(this.args.onChangeSort);
  }

  @action
  reply() {
    if (!this.currentUser) {
      return getOwner(this).lookup("route:application").send("showLogin");
    }

    return this.args.replyAction?.();
  }

  @action
  jumpToOp() {
    this.atOp = true;
    this.activePostNumber = null;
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
      this.atOp = false;
      this.activePostNumber = lastItem.postNumber;
    }
    const rootsEl = document.querySelector(".nested-view__roots");
    // Past the end of the replies, so the load-more sentinel after them comes into view.
    const top = rootsEl
      ? window.scrollY +
        rootsEl.getBoundingClientRect().bottom -
        window.innerHeight +
        END_OF_REPLIES_OVERSCROLL_PX
      : document.documentElement.scrollHeight;
    window.scrollTo({
      top: Math.max(0, top),
      behavior: prefersReducedMotion() ? "auto" : "smooth",
    });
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
      this.#jumpToPost(this.activeItem.rootPostNumber);
    } else if (this.currentRootIndex > 0) {
      const prevBand = bands[this.currentRootIndex - 1];
      this.#jumpToPost(prevBand.rootPostNumber);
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
      this.#jumpToPost(bands[0].rootPostNumber);
      if (this.isDrawer) {
        this.args.onCloseDrawer?.();
      }
      return;
    }

    const nextIdx = this.currentRootIndex + 1;
    if (nextIdx < bands.length) {
      this.#jumpToPost(bands[nextIdx].rootPostNumber);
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
        this.#jumpToPost(updatedBands[prevCount].rootPostNumber);
      }
      if (this.isDrawer) {
        this.args.onCloseDrawer?.();
      }
    }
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
    this.#jumpToPost(this.previewItem.postNumber);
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

    this.#panAroundItem(item);

    if (!this.isDrawer) {
      this.#scrollPageToItem(item, { instant: true });
    }
  }

  @action
  handleDragEnd(event) {
    // Dragging pans the map under the pointer, so re-hit-testing here could pick a different bar.
    const item =
      this.hoveredItem || this.#updateHoverFromClientY(event.clientY);
    this.dragging = false;

    if (item) {
      this.#jumpToPost(item.postNumber);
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
        this.#jumpToPost(items[nextIdx].postNumber);
        break;
      }
      case "ArrowUp": {
        event.preventDefault();
        const curIdx = this.activeItem?.index ?? 0;
        if (curIdx <= 0) {
          this.jumpToOp();
        } else {
          this.#jumpToPost(items[curIdx - 1].postNumber);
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

  // Scrolling drives the selection, but a topic that fits the viewport never scrolls.
  #jumpToPost(postNumber) {
    if (this.layout.postNumberToIndex.has(postNumber)) {
      this.atOp = false;
      this.activePostNumber = postNumber;
    }
    this.args.onJumpToPost?.(postNumber);
  }

  #updateMaxTrackHeight() {
    const headerHeight = this.header.headerOffset || 60;
    const composerHeight = this.composer.visible
      ? document.getElementById("reply-control")?.offsetHeight || 0
      : 0;
    const available = window.innerHeight - headerHeight - composerHeight - 280;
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
      -8,
      Math.min(Math.max(0, this.trackHeight - 72), this.#tooltipY - 28)
    );
    this.#tooltipEl.style.transform = `translateY(${clamped}px)`;
  }

  #applyPanOffset() {
    if (this.#mapGroupEl) {
      this.#mapGroupEl.style.transform = `translateY(${-this.#contentOffsetY}px)`;
    }
    if (this.#viewportEl) {
      const maxOffset = Math.max(
        0,
        this.layout.contentHeight - this.trackHeight
      );
      this.#viewportEl.classList.toggle(
        "--fade-top",
        maxOffset > 0 && this.#contentOffsetY > 2
      );
      this.#viewportEl.classList.toggle(
        "--fade-bottom",
        maxOffset > 0 && this.#contentOffsetY < maxOffset - 2
      );
    }
  }

  #panAroundItem(item) {
    const contentHeight = this.layout.contentHeight;
    const trackHeight = this.trackHeight;
    const maxOffset = Math.max(0, contentHeight - trackHeight);
    const centerProgress =
      contentHeight > 0 ? item.y / Math.max(1, contentHeight) : 0;
    this.#contentOffsetY = maxOffset * Math.max(0, Math.min(1, centerProgress));
    this.#applyPanOffset();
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
    const anchorY = viewportTop + NESTED_READING_OFFSET;

    const rootsRect = rootsEl?.getBoundingClientRect();
    const viewingOp =
      rootsRect && rootsRect.top > anchorY + 48 && window.scrollY < 260;

    const nextVisible = new Set();
    let minIdx = Infinity;
    let maxIdx = -1;
    let anchorItem = null;
    let bestAnchorDistance = Infinity;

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

      nextVisible.add(postNumber);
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
      if (startItem && endItem) {
        minIdx = startItem.index;
        maxIdx = endItem.index;
        anchorItem = startItem;
        for (let i = minIdx; i <= maxIdx; i++) {
          nextVisible.add(items[i].postNumber);
        }
      }
    }

    if (!setsEqual(this.inViewportPostNumbers, nextVisible)) {
      this.inViewportPostNumbers = nextVisible;
    }

    if (viewingOp) {
      if (!this.atOp) {
        this.atOp = true;
      }
      if (this.activePostNumber !== null) {
        this.activePostNumber = null;
      }
    } else if (anchorItem) {
      if (this.atOp) {
        this.atOp = false;
      }
      if (this.activePostNumber !== anchorItem.postNumber) {
        this.activePostNumber = anchorItem.postNumber;
      }
    }

    const nextLabel = this.positionLabel;
    if (nextLabel !== this.#lastReportedLabel) {
      this.#lastReportedLabel = nextLabel;
      this.args.onPositionChange?.(nextLabel);
    }

    const maxOffset = Math.max(0, contentHeight - trackHeight);
    if (maxOffset > 0 && minIdx <= maxIdx && items[minIdx] && items[maxIdx]) {
      const first = items[minIdx];
      const last = items[maxIdx];
      const midY = (first.y + last.y + last.height) / 2;
      const desiredOffset = midY - trackHeight / 2;
      this.#contentOffsetY = Math.max(0, Math.min(maxOffset, desiredOffset));
    } else if (minIdx === Infinity) {
      this.#contentOffsetY = 0;
    } else {
      this.#contentOffsetY = 0;
    }

    this.#applyPanOffset();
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
            {{this.restoreFocusOnClose}}
            {{dTrapTab}}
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

            <div class="nested-minimap-drawer__controls">
              {{#if this.showSortControl}}
                <NestedSortSelector
                  @current={{@sort}}
                  @onChange={{@onChangeSort}}
                />
              {{/if}}

              <NestedViewToggle @topic={{@topic}} />
              {{#if this.currentUser}}
                <TopicNotificationsButton
                  @expanded={{false}}
                  @topic={{@topic}}
                />
              {{/if}}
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
                    <MinimapTicks
                      @contentHeight={{this.layout.contentHeight}}
                      @items={{this.renderedItems}}
                      @trackWidth={{this.trackWidth}}
                      @viewBox={{this.svgViewBox}}
                    />
                  </div>
                </div>
              </div>
            </div>
            {{! Menus opened from the drawer render here so they stack above its backdrop. }}
            <div
              class="nested-minimap-drawer__float-outlet"
              data-float-outlet
            ></div>
          </div>
        </div>
      {{/if}}
    {{else}}
      <aside
        aria-label={{i18n "nested_replies.minimap.aria_label"}}
        class="nested-minimap-rail"
      >
        <div class="nested-minimap-rail__controls">
          <TopicAdminMenu
            @convertToPrivateMessage={{this.topicController.convertToPrivateMessage}}
            @convertToPublicTopic={{this.topicController.convertToPublicTopic}}
            @deleteTopic={{this.topicController.deleteTopic}}
            @recoverTopic={{this.topicController.recoverTopic}}
            @resetBumpDate={{this.topicController.resetBumpDate}}
            @showChangeTimestamp={{this.topicRoute.showChangeTimestamp}}
            @showFeatureTopic={{this.topicRoute.showFeatureTopic}}
            @showTopicSlowModeUpdate={{this.topicRoute.showTopicSlowModeUpdate}}
            @showTopicTimerModal={{this.topicRoute.showTopicTimerModal}}
            @toggleArchived={{this.topicController.toggleArchived}}
            @toggleClosed={{this.topicController.toggleClosed}}
            @toggleMultiSelect={{this.topicController.toggleMultiSelect}}
            @toggleVisibility={{this.topicController.toggleVisibility}}
            @topic={{@topic}}
          />

          {{#if @topic.has_localized_content}}
            <TopicContentLanguagePreferences />
          {{/if}}
        </div>

        {{#if this.showSortControl}}
          <div class="nested-minimap-rail__sort">
            <NestedSortSelector
              @compact={{true}}
              @current={{@sort}}
              @onChange={{@onChangeSort}}
              @placement="bottom-end"
            />
          </div>
        {{/if}}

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
            {{this.positionLabel}}
          </button>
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
              <MinimapTicks
                @contentHeight={{this.layout.contentHeight}}
                @items={{this.renderedItems}}
                @trackWidth={{this.trackWidth}}
                @viewBox={{this.svgViewBox}}
              />
            </div>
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
                <span
                  class="nested-minimap-tooltip__location"
                >{{this.previewLocationLabel}}</span>
              </div>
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

        <div class="nested-minimap-rail__footer">
          <div class="nested-minimap-rail__nav">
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
            <button
              aria-label={{i18n "nested_replies.minimap.bottom_title"}}
              class="btn-flat nested-minimap__step-btn"
              title={{i18n "nested_replies.minimap.bottom_title"}}
              type="button"
              {{on "click" this.jumpToEnd}}
            >
              {{dIcon "angles-down"}}
            </button>
          </div>
        </div>

        <div
          class={{dConcatClass
            "nested-minimap-rail__footer-controls"
            (if this.composer.visible "--hidden")
          }}
        >
          <PluginOutlet
            @name="nested-view-floating-actions"
            @outletArgs={{lazyHash topic=@topic}}
          />

          {{#if this.showReplyButton}}
            <DButton
              class="btn-default create reply-to-post nested-view__floating-reply"
              title={{i18n "topic.reply.help"}}
              @action={{this.reply}}
              @ariaLabel="topic.reply.title"
              @icon="reply"
            />
          {{/if}}

          {{#if this.currentUser}}
            <TopicNotificationsButton
              @contentClass="topic-timeline-notifications-tracking-content"
              @expanded={{false}}
              @topic={{@topic}}
            />
          {{/if}}
        </div>
        {{#unless this.atOp}}
          <NestedViewToggle @topic={{@topic}} />
        {{/unless}}
      </aside>
    {{/if}}
  </template>
}
