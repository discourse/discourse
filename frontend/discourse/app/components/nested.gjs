import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { helper } from "@ember/component/helper";
import { action } from "@ember/object";
import didInsert from "@ember/render-modifiers/modifiers/did-insert";
import didUpdate from "@ember/render-modifiers/modifiers/did-update";
import { cancel, next, schedule } from "@ember/runloop";
import { service } from "@ember/service";
import MoreTopics from "discourse/components/more-topics";
import PluginOutlet from "discourse/components/plugin-outlet";
import TopicContentLanguagePreferences from "discourse/components/topic-content-language-preferences";
import lazyHash from "discourse/helpers/lazy-hash";
import discourseDebounce from "discourse/lib/debounce";
import { bind } from "discourse/lib/decorators";
import { visible } from "discourse/lib/dom-utils";
import EmbedMode from "discourse/lib/embed-mode";
import getURL, { withoutPrefix } from "discourse/lib/get-url";
import TrackedMediaQuery from "discourse/lib/tracked-media-query";
import DiscourseURL from "discourse/lib/url";
import { prefersReducedMotion } from "discourse/lib/utilities";
import PostStreamViewportTracker from "discourse/modifiers/post-stream-viewport-tracker";
import { includes } from "discourse/truth-helpers";
import DButton from "discourse/ui-kit/d-button";
import DConditionalLoadingSpinner from "discourse/ui-kit/d-conditional-loading-spinner";
import DLoadMore from "discourse/ui-kit/d-load-more";
import dAvatar from "discourse/ui-kit/helpers/d-avatar";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import { i18n } from "discourse-i18n";
import NestedFloatingActions from "./nested/floating-actions.gjs";
import NestedHeader from "./nested/header.gjs";
import NestedOp from "./nested/op.gjs";
import NestedPost from "./nested/post.gjs";
import NestedSortSelector from "./nested/sort-selector.gjs";
import NestedTopicActions from "./nested/topic-actions.gjs";
import NestedTreeMinimap from "./nested/tree-minimap.gjs";

const postExcerpt = helper(([post]) => {
  const element = document.createElement("div");
  element.innerHTML = post.cooked ?? "";

  return element.textContent?.replace(/\s+/g, " ").trim();
});

// Depth is zero-based; depth 3 matches the server's root preload depth.
const MOBILE_ROOT_VIEW_COLLAPSE_DEPTH = 3;
const STORED_SCROLL_ANCHORS = Object.create(null);
const SCROLL_ANCHOR_PERSIST_DEBOUNCE_MS = 150;
const INITIAL_UNCLOAKED_POST_BUDGET = 20;
const APPENDED_UNCLOAKED_POST_BUDGET = 12;
const INITIAL_UNCLOAKED_VIEWPORT_MULTIPLIER = 2.2;

// Exported so system specs can wait out the full restoration window.
export const SCROLL_RESTORE_WINDOW_MS = 1250;

function estimatePostHeight(post) {
  const cookedLen = post?.cooked?.length || 0;
  return 140 + Math.min(450, Math.round(cookedLen * 0.22));
}

function estimateSubtreeMetrics(
  node,
  depth = 0,
  collapseFromDepth = null,
  expansionState = null
) {
  if (!node?.post) {
    return { postCount: 0, height: 0 };
  }

  const state = expansionState?.get(node.post.post_number);
  if (state?.collapsed) {
    return { postCount: 1, height: 48 };
  }

  let postCount = 1;
  let height = estimatePostHeight(node.post);

  const children = node.children;
  const childrenExpanded =
    state !== undefined
      ? state.expanded
      : collapseFromDepth == null || depth < collapseFromDepth;
  if (children?.length && childrenExpanded) {
    for (const child of children) {
      const childMetrics = estimateSubtreeMetrics(
        child,
        depth + 1,
        collapseFromDepth,
        expansionState
      );
      postCount += childMetrics.postCount;
      height += childMetrics.height;
    }
  }

  return { postCount, height };
}

/**
 * @typedef {{ post: import("discourse/models/post").default, children: NestedPostNode[], _renderKey?: number | string }} NestedPostNode
 */
export default class Nested extends Component {
  @service appEvents;
  @service currentUser;
  @service header;
  @service router;
  @service screenTrack;
  @service site;
  @service siteSettings;

  @tracked focusDirection = "forward";
  @tracked focusedPath = [];

  /** @type {{ postNumber: number, offsetFromTop: number, scrollY?: number } | null} */
  @tracked mobileReturnAnchor = null;
  @tracked minimapDrawerOpen = false;
  @tracked minimapPositionLabel = i18n("nested_replies.minimap.op");
  minimapWidthQuery = new TrackedMediaQuery("(min-width: 925px)");
  viewportTracker = new PostStreamViewportTracker({ monotonic: false });
  #initialFocusedPathKey = null;
  #focusedPathsByPostNumber = new Map();
  #pendingJumpPostNumber = null;
  #scrollAttempts = 0;
  #maxScrollAttempts = 20;
  #nextTimer = null;
  #retryTimer = null;
  #highlightTimer = null;
  #highlightedPost = null;
  #lastScrollKey = null;
  #lastRestoredScrollY = null;
  #activeScrollAnchorKey = null;
  #cancelledScrollAnchorKey = null;
  #restoringStoredScroll = false;
  #scrollRestoreCompletionTimer = null;
  #scrollRestoreTimers = [];
  #scrollPersistTimer = null;
  #initialWindowScrollY = 0;
  #didInsertCompleted = false;
  #lastPrecloakedRootNodes = null;
  #lastPrecloakedTopicId = null;
  #lastPrecloakedRootCount = 0;
  #lastFirstRootPostId = null;
  #onPopstate = () => {
    this.#restoringStoredScroll = true;
    next(this, this.syncFocusFromURL);
  };
  #onScroll = () => this.#handleScroll();
  #onUserScrollIntent = () => this.#cancelUserScrollRestoration();
  #onUserScrollKey = (event) => {
    if (
      [
        "ArrowDown",
        "ArrowUp",
        "End",
        "Home",
        "PageDown",
        "PageUp",
        " ",
      ].includes(event.key)
    ) {
      this.#cancelUserScrollRestoration();
    }
  };
  #onPageHide = () => this.persistScrollAnchor();
  #onRouteWillChange = () => {
    this.captureRootHeights();
    this.persistScrollAnchor();
  };

  constructor() {
    super(...arguments);
    this.#initialWindowScrollY = window.scrollY;
    this.#restoringStoredScroll = Boolean(
      this.args.scrollAnchor || this.#loadStoredScrollAnchor()
    );
    this.applyInitialFocusedPath();
    window.addEventListener("popstate", this.#onPopstate);
    window.addEventListener("scroll", this.#onScroll, { passive: true });
    window.addEventListener("touchmove", this.#onUserScrollIntent, {
      passive: true,
    });
    window.addEventListener("wheel", this.#onUserScrollIntent, {
      passive: true,
    });
    window.addEventListener("keydown", this.#onUserScrollKey);
    window.addEventListener("pagehide", this.#onPageHide);
    this.router.on("routeWillChange", this.#onRouteWillChange);
    this.appEvents.on("keyboard:move-selection", this, this.maybeLoadMoreRoots);
    this.appEvents.on(
      "nested:scroll-to-target",
      this,
      this.forceScheduleTargetScroll
    );
    this.appEvents.on(
      "nested-replies:scroll-restored",
      this,
      this.clearMobileReturnAnchor
    );
  }

  willDestroy() {
    super.willDestroy(...arguments);
    this.appEvents.off(
      "keyboard:move-selection",
      this,
      this.maybeLoadMoreRoots
    );
    this.appEvents.off(
      "nested:scroll-to-target",
      this,
      this.forceScheduleTargetScroll
    );
    this.appEvents.off(
      "nested-replies:scroll-restored",
      this,
      this.clearMobileReturnAnchor
    );
    cancel(this.#nextTimer);
    cancel(this.#retryTimer);
    cancel(this.#scrollPersistTimer);
    this.#cancelScrollRestoration();
    this.#clearTargetHighlight();
    this.captureRootHeights();
    this.persistScrollAnchor();
    window.removeEventListener("popstate", this.#onPopstate);
    window.removeEventListener("scroll", this.#onScroll);
    window.removeEventListener("touchmove", this.#onUserScrollIntent);
    window.removeEventListener("wheel", this.#onUserScrollIntent);
    window.removeEventListener("keydown", this.#onUserScrollKey);
    window.removeEventListener("pagehide", this.#onPageHide);
    this.router.off("routeWillChange", this.#onRouteWillChange);
    this.minimapWidthQuery.teardown();
    this.viewportTracker.destroy();
  }

  /** @returns {NestedPostNode[]} */
  get emptyPath() {
    return [];
  }

  get isMobileFocused() {
    return this.site.mobileView && this.focusedPath.length > 0;
  }

  get minimapEnabled() {
    return this.siteSettings.nested_replies_minimap_enabled;
  }

  get hasMinimap() {
    return (
      this.minimapEnabled &&
      !EmbedMode.enabled &&
      !this.isMobileFocused &&
      (this.args.rootNodes?.length || 0) > 0
    );
  }

  get showDesktopMinimap() {
    return (
      this.hasMinimap && !this.site.mobileView && this.minimapWidthQuery.matches
    );
  }

  get showMobileMinimapTrigger() {
    return this.hasMinimap && !this.showDesktopMinimap;
  }

  get layoutClass() {
    return [
      "nested-view-layout",
      this.showDesktopMinimap ? "--with-minimap" : null,
    ]
      .filter(Boolean)
      .join(" ");
  }

  get viewClass() {
    return [
      "nested-view",
      this.args.contextMode ? "nested-context-view" : null,
      this.isMobileFocused ? "-mobile-focused" : null,
    ]
      .filter(Boolean)
      .join(" ");
  }

  get showContextBanner() {
    return this.args.contextMode && !this.site.mobileView;
  }

  get showParentContextLink() {
    return this.args.contextNoAncestors || this.args.ancestorsTruncated;
  }

  get mobileFocusClass() {
    return `nested-view__mobile-focus --${this.focusDirection}`;
  }

  get collapseFromDepth() {
    if (this.args.collapseReplies) {
      if (this.args.contextMode) {
        return this.args.rootNodes?.[0]?.post?.post_number ===
          this.args.targetPostNumber
          ? 1
          : null;
      }

      if (this.isMobileFocused) {
        return this.focusedPath.length > 1 ? null : 1;
      }

      return 0;
    }

    if (this.site.mobileView) {
      return MOBILE_ROOT_VIEW_COLLAPSE_DEPTH;
    }

    return null;
  }

  get rootScrollAnchor() {
    return this.mobileReturnAnchor || this.args.scrollAnchor;
  }

  get rootPostScrollAnchor() {
    return this.postLevelScrollAnchor(this.rootScrollAnchor);
  }

  get focusedPostScrollAnchor() {
    return this.postLevelScrollAnchor(this.args.scrollAnchor);
  }

  get focusedNode() {
    return this.focusedPath.at(-1);
  }

  get focusedNodes() {
    return this.focusedNode ? [this.focusedNode] : [];
  }

  get ancestorPath() {
    return this.focusedPath.slice(0, -1);
  }

  get initialFocusedPathKey() {
    return this.#focusedPathKey(this.args.initialFocusedPath);
  }

  get targetScrollKey() {
    return `${this.args.targetPostNumber}:${this.args.rootNodes?.[0]?._renderKey}`;
  }

  get #storedScrollAnchors() {
    return STORED_SCROLL_ANCHORS;
  }

  @action
  maybeLoadMoreRoots({ selectedArticle, articles }) {
    if (!this.args.hasMoreRoots || this.args.loadingMore) {
      return;
    }
    if (selectedArticle === articles[articles.length - 1]) {
      this.args.loadMoreRoots?.();
    }
  }

  postLevelScrollAnchor(anchor) {
    return anchor?.liveRefresh || Number.isFinite(anchor?.scrollY)
      ? null
      : anchor;
  }

  @action
  focusPath(path, returnAnchor) {
    if (!this.site.mobileView) {
      return;
    }

    if (!this.isMobileFocused) {
      this.mobileReturnAnchor =
        returnAnchor ||
        this.findScrollAnchor() ||
        this.scrollAnchorForPath(path);
      this.args.saveScrollPosition?.(this.mobileReturnAnchor);
      this.#saveStoredScrollAnchor(this.mobileReturnAnchor, null);
    }

    this.focusDirection =
      path.length >= this.focusedPath.length ? "forward" : "back";
    this.focusedPath = path;
    this.#registerFocusedPath(path);
    this.#pushURLForFocusedPath(path);
  }

  @action
  returnToAncestor(index) {
    this.focusPath(this.focusedPath.slice(0, index + 1));
  }

  @action
  clearFocus() {
    if (this.args.contextMode) {
      this.args.viewFullThread?.();
      return;
    }

    this.focusDirection = "back";
    this.mobileReturnAnchor ??= this.scrollAnchorForPath(this.focusedPath);
    this.focusedPath = [];
    this.#replaceURLForFocusedPath([]);
  }

  @action
  openMinimapDrawer() {
    this.minimapDrawerOpen = true;
  }

  @action
  closeMinimapDrawer() {
    this.minimapDrawerOpen = false;
  }

  @action
  updateMinimapPositionLabel(label) {
    if (this.minimapPositionLabel !== label) {
      this.minimapPositionLabel = label;
    }
  }

  @action
  jumpToMinimapPost(postNumber) {
    if (!postNumber) {
      return;
    }

    this.#cancelScrollRestoration({ clearAnchor: true });
    this.#pendingJumpPostNumber = postNumber;
    cancel(this.#nextTimer);
    cancel(this.#retryTimer);
    this.#clearTargetHighlight();
    this.#scrollAttempts = 0;
    this.#scrollToTarget();
  }

  @action
  clearMobileReturnAnchor() {
    this.mobileReturnAnchor = null;
    this.args.clearScrollAnchor?.();
  }

  @bind
  getCloakingData(post) {
    this.#ensureRootsPrecloaked();
    return this.viewportTracker.getCloakingData(post);
  }

  @bind
  precloakChildNodes(childNodes, depth) {
    if (
      !childNodes?.length ||
      this.args.contextMode ||
      this.args.targetPostNumber
    ) {
      return;
    }

    for (const child of childNodes) {
      if (!child?.post) {
        continue;
      }

      const { height } = estimateSubtreeMetrics(
        child,
        depth,
        this.collapseFromDepth,
        this.args.expansionState
      );
      this.viewportTracker.precloakPost(child.post, height);
    }
  }

  captureRootHeights() {
    if (this.isDestroying || this.args.contextMode || this.isMobileFocused) {
      return;
    }

    const heights = this.viewportTracker.captureCloakedAndMeasuredHeights();
    if (Object.keys(heights).length > 0) {
      this.args.saveRootHeights?.(heights);
    }
  }

  @action
  captureScrollAnchor() {
    return this.findScrollAnchor();
  }

  @action
  persistScrollAnchor() {
    cancel(this.#scrollPersistTimer);
    this.#scrollPersistTimer = null;

    if (this.isDestroying || this.#restoringStoredScroll) {
      return;
    }

    const anchor = this.findScrollAnchor();
    if (anchor) {
      this.args.saveScrollPosition?.(anchor);
      const targetPostNumber = this.isMobileFocused
        ? null
        : this.args.postNumber;
      const controllerWroteSession =
        Boolean(this.args.saveScrollPosition) &&
        !this.isMobileFocused &&
        !this.args.contextNoAncestors;
      this.#saveStoredScrollAnchor(anchor, targetPostNumber, {
        writeSession: !controllerWroteSession,
      });
    }
  }

  @action
  restoreStoredScrollAnchor() {
    const anchor = this.args.scrollAnchor || this.#loadStoredScrollAnchor();
    if (!anchor) {
      this.#didInsertCompleted = true;
      return;
    }

    this.#cancelledScrollAnchorKey = null;
    this.#restoreScrollAnchorAfterRender(anchor);
  }

  @action
  restoreUpdatedScrollAnchor() {
    if (!this.args.scrollAnchor) {
      return;
    }

    const anchorKey = this.#scrollAnchorRestoreKey(this.args.scrollAnchor);
    if (anchorKey && anchorKey === this.#cancelledScrollAnchorKey) {
      return;
    }

    this.#restoreScrollAnchorAfterRender(this.args.scrollAnchor);
  }

  findScrollAnchor() {
    let best = null;
    let bestDistance = Infinity;

    const onScreen = Object.values(this.viewportTracker.postsOnScreen);
    if (onScreen.length > 0) {
      for (const { post, element } of onScreen) {
        if (!post || post.post_number === 1 || !element?.isConnected) {
          continue;
        }

        const postElement = element.closest(".nested-post") || element;
        if (
          !postElement.closest(".nested-view__roots") ||
          !visible(postElement)
        ) {
          continue;
        }

        const rect = postElement.getBoundingClientRect();
        const distance = Math.abs(rect.top);
        if (distance < bestDistance) {
          bestDistance = distance;
          best = {
            postNumber: post.post_number,
            offsetFromTop: rect.top,
            scrollY: window.scrollY,
          };
        }
      }

      if (best) {
        return best;
      }
    }

    const articles = document.querySelectorAll(
      ".nested-view__roots .nested-post [data-post-number]"
    );

    for (const article of articles) {
      const postElement = article.closest(".nested-post") || article;
      if (!visible(postElement)) {
        continue;
      }

      const rect = postElement.getBoundingClientRect();
      const distance = Math.abs(rect.top);
      if (distance < bestDistance) {
        bestDistance = distance;
        best = {
          postNumber: Number(article.dataset.postNumber),
          offsetFromTop: rect.top,
          scrollY: window.scrollY,
        };
      }
    }

    return best;
  }

  scrollAnchorForPath(path) {
    const rootNode = path?.[0];
    const postNumber = rootNode?.post?.post_number;
    if (!postNumber) {
      return null;
    }

    const postElement = document.querySelector(
      `.nested-view [data-post-number="${postNumber}"]`
    );
    const element = postElement?.closest(".nested-post") || postElement;
    if (!element) {
      return { postNumber, offsetFromTop: this.header.headerOffset };
    }

    return {
      postNumber,
      offsetFromTop: element.getBoundingClientRect().top,
      scrollY: window.scrollY,
    };
  }

  @action
  scrollMobileFocusIntoContext(element) {
    if (!this.isMobileFocused || this.isDestroying) {
      return;
    }

    const ancestorRows = element.querySelectorAll(
      ".nested-view__mobile-ancestor"
    );
    const target =
      ancestorRows[ancestorRows.length - 1] ||
      element.querySelector(".nested-view__mobile-focus-back");
    if (!target) {
      return;
    }

    const rect = target.getBoundingClientRect();
    window.scrollTo({
      top: window.scrollY + rect.top - this.#stickyHeaderBottom(),
      behavior: "auto",
    });
  }

  @action
  applyInitialFocusedPath() {
    if (!this.site.mobileView) {
      return;
    }

    const key = this.initialFocusedPathKey;

    if (!this.args.initialFocusedPath?.length) {
      this.#initialFocusedPathKey = key;
      if (this.focusedPath.length > 0) {
        this.focusDirection = "back";
        this.focusedPath = [];
      }
      return;
    }

    if (key === this.#initialFocusedPathKey) {
      return;
    }

    this.#initialFocusedPathKey = key;
    this.focusDirection = "forward";
    this.focusedPath = this.args.initialFocusedPath;
    this.#registerFocusedPath(this.focusedPath);
  }

  @action
  syncFocusFromURL() {
    if (this.isDestroying || !this.site.mobileView) {
      return;
    }

    const postNumber = this.#postNumberFromCurrentURL();
    if (postNumber === undefined) {
      return;
    }

    if (!postNumber) {
      const storedAnchor = this.#loadStoredScrollAnchor();
      const anchor =
        this.mobileReturnAnchor ||
        storedAnchor ||
        (this.focusedPath.length > 0
          ? this.scrollAnchorForPath(this.focusedPath)
          : null);

      this.args.setFocusedPostNumber?.(null, []);
      if (this.focusedPath.length > 0) {
        this.focusDirection = "back";
      }
      this.mobileReturnAnchor = anchor;
      this.focusedPath = [];

      if (anchor) {
        this.#restoreScrollAnchorAfterRender(anchor);
      } else {
        this.#restoringStoredScroll = false;
      }
      return;
    }

    const path = this.#focusedPathsByPostNumber.get(postNumber);
    if (!path) {
      this.#restoringStoredScroll = false;
      return;
    }

    this.args.setFocusedPostNumber?.(postNumber, path);
    this.focusDirection =
      path.length >= this.focusedPath.length ? "forward" : "back";
    this.focusedPath = path;
    this.#restoringStoredScroll = false;
  }

  @action
  scheduleTargetScroll() {
    this.#scheduleTargetScroll();
  }

  @action
  forceScheduleTargetScroll() {
    this.#scheduleTargetScroll({ force: true });
  }

  #handleScroll() {
    if (!this.#restoringStoredScroll) {
      this.#scrollPersistTimer = discourseDebounce(
        this,
        this.persistScrollAnchor,
        SCROLL_ANCHOR_PERSIST_DEBOUNCE_MS
      );
      return;
    }

    if (this.args.scrollAnchor?.liveRefresh || this.#isRestoredScrollEcho()) {
      return;
    }

    this.#cancelledScrollAnchorKey =
      this.#activeScrollAnchorKey ||
      this.#scrollAnchorRestoreKey(this.args.scrollAnchor);
    this.#cancelScrollRestoration({ clearAnchor: true });
    this.#scrollPersistTimer = discourseDebounce(
      this,
      this.persistScrollAnchor,
      SCROLL_ANCHOR_PERSIST_DEBOUNCE_MS
    );
  }

  #ensureRootsPrecloaked() {
    const rootNodes = this.args.rootNodes;
    const topicId = this.args.topic?.id;

    // The topic can already be gone while the previous tree is torn down.
    if (
      this.isDestroying ||
      !this.args.topic ||
      !rootNodes?.length ||
      this.args.contextMode ||
      this.args.targetPostNumber ||
      this.isMobileFocused
    ) {
      return;
    }

    if (
      rootNodes === this.#lastPrecloakedRootNodes &&
      topicId === this.#lastPrecloakedTopicId
    ) {
      return;
    }

    const firstRootPostId = rootNodes[0]?.post?.id ?? null;
    const isAppendingRoots =
      topicId === this.#lastPrecloakedTopicId &&
      firstRootPostId != null &&
      firstRootPostId === this.#lastFirstRootPostId &&
      this.#lastPrecloakedRootCount > 0 &&
      rootNodes.length > this.#lastPrecloakedRootCount;

    const prevCount = isAppendingRoots ? this.#lastPrecloakedRootCount : 0;
    this.#lastPrecloakedRootNodes = rootNodes;
    this.#lastPrecloakedTopicId = topicId;
    this.#lastPrecloakedRootCount = rootNodes.length;
    this.#lastFirstRootPostId = firstRootPostId;

    const viewportHeight = window.innerHeight || 900;

    const restoreAnchor =
      this.args.scrollAnchor || this.#loadStoredScrollAnchor();
    const cachedHeights = this.args.cachedRootHeights;

    if (restoreAnchor && !isAppendingRoots) {
      // Without exact saved heights (e.g. hard reload with sessionStorage anchor),
      // skip estimated pre-cloaking so exact pixel scroll restoration stays accurate.
      if (!cachedHeights || !Number.isFinite(restoreAnchor.scrollY)) {
        return;
      }

      const targetY = restoreAnchor.scrollY;
      const minY = Math.max(0, targetY - viewportHeight);
      const maxY = targetY + viewportHeight * 2;

      const precloakForRestore = (nodes, depth, startY) => {
        let y = startY;

        for (const node of nodes) {
          if (!node?.post) {
            continue;
          }

          const h =
            cachedHeights[node.post.id] ??
            estimateSubtreeMetrics(
              node,
              depth,
              this.collapseFromDepth,
              this.args.expansionState
            ).height;
          const overlaps = y + h >= minY && y <= maxY;

          if (!overlaps) {
            this.viewportTracker.precloakPost(node.post, h);
          } else {
            const state = this.args.expansionState?.get(node.post.post_number);
            const childrenExpanded =
              !state?.collapsed &&
              (state !== undefined
                ? state.expanded
                : this.collapseFromDepth == null ||
                  depth < this.collapseFromDepth);

            if (node.children?.length && childrenExpanded) {
              const childrenHeight = node.children.reduce(
                (sum, child) =>
                  sum +
                  (cachedHeights[child.post.id] ??
                    estimateSubtreeMetrics(
                      child,
                      depth + 1,
                      this.collapseFromDepth,
                      this.args.expansionState
                    ).height),
                0
              );
              const ownHeight = Math.max(
                estimatePostHeight(node.post),
                h - childrenHeight
              );
              precloakForRestore(node.children, depth + 1, y + ownHeight);
            }
          }

          y += h;
        }
      };

      precloakForRestore(rootNodes, 0, 400);
      return;
    }

    let uncloakedPosts = 0;
    let estimatedY = 0;
    const heightBudget = viewportHeight * INITIAL_UNCLOAKED_VIEWPORT_MULTIPLIER;
    const postBudget = isAppendingRoots
      ? APPENDED_UNCLOAKED_POST_BUDGET
      : INITIAL_UNCLOAKED_POST_BUDGET;

    const precloakByBudget = (nodes, depth) => {
      for (const node of nodes) {
        if (!node?.post) {
          continue;
        }

        const withinBudget =
          uncloakedPosts === 0 ||
          (uncloakedPosts < postBudget && estimatedY < heightBudget);

        if (!withinBudget) {
          const { height } = estimateSubtreeMetrics(
            node,
            depth,
            this.collapseFromDepth,
            this.args.expansionState
          );
          this.viewportTracker.precloakPost(node.post, height);
          continue;
        }

        const state = this.args.expansionState?.get(node.post.post_number);
        uncloakedPosts++;
        estimatedY += state?.collapsed ? 48 : estimatePostHeight(node.post);

        const childrenExpanded =
          !state?.collapsed &&
          (state !== undefined
            ? state.expanded
            : this.collapseFromDepth == null || depth < this.collapseFromDepth);

        if (node.children?.length && childrenExpanded) {
          precloakByBudget(node.children, depth + 1);
        }
      }
    };

    precloakByBudget(rootNodes.slice(prevCount), 0);
  }

  #isRestoredScrollEcho() {
    return (
      this.#lastRestoredScrollY != null &&
      Math.abs(window.scrollY - this.#lastRestoredScrollY) <= 2
    );
  }

  #cancelUserScrollRestoration() {
    if (!this.#restoringStoredScroll && !this.args.scrollAnchor) {
      return;
    }

    this.#cancelledScrollAnchorKey =
      this.#activeScrollAnchorKey ||
      this.#scrollAnchorRestoreKey(this.args.scrollAnchor);
    this.#cancelScrollRestoration({ clearAnchor: true });
    this.persistScrollAnchor();
  }

  #cancelScrollRestoration({ clearAnchor = false } = {}) {
    for (const timer of this.#scrollRestoreTimers) {
      clearTimeout(timer);
    }
    this.#scrollRestoreTimers = [];

    clearTimeout(this.#scrollRestoreCompletionTimer);
    this.#scrollRestoreCompletionTimer = null;
    if (clearAnchor) {
      this.args.clearScrollAnchor?.();
    }
    this.#activeScrollAnchorKey = null;
    this.#lastRestoredScrollY = null;
    this.#restoringStoredScroll = false;
  }

  #restoreScrollAnchorAfterRender(anchor) {
    this.#cancelScrollRestoration();
    this.#activeScrollAnchorKey = this.#scrollAnchorRestoreKey(anchor);
    this.#restoringStoredScroll = true;

    // Avoid reading window.scrollY synchronously during initial didInsert, which
    // forces a full layout of newly mounted posts before first paint.
    const initialScrollY = this.#didInsertCompleted
      ? window.scrollY
      : this.#initialWindowScrollY;

    schedule("afterRender", () => {
      this.#didInsertCompleted = true;

      if (!this.#restoringStoredScroll) {
        return;
      }

      if (
        !anchor.liveRefresh &&
        Math.abs(window.scrollY - initialScrollY) > 2
      ) {
        this.#cancelScrollRestoration({ clearAnchor: true });
        return;
      }

      this.#restoreScrollAnchor(anchor);
      for (const delay of [50, 150, 300, 600, 1000]) {
        const timer = setTimeout(() => {
          if (this.#restoringStoredScroll) {
            this.#restoreScrollAnchor(anchor);
          }
        }, delay);
        this.#scrollRestoreTimers.push(timer);
      }
      this.#scrollRestoreCompletionTimer = setTimeout(() => {
        this.#cancelScrollRestoration({ clearAnchor: true });
      }, SCROLL_RESTORE_WINDOW_MS);
    });
  }

  #restoreScrollAnchor(anchor) {
    if (Number.isFinite(anchor.scrollY)) {
      window.scrollTo(0, anchor.scrollY);
      this.#lastRestoredScrollY = window.scrollY;
      return;
    }

    const article = document.querySelector(
      `.nested-post [data-post-number="${anchor.postNumber}"]`
    );
    const element = article?.closest(".nested-post") || article;
    if (element) {
      const rect = element.getBoundingClientRect();
      window.scrollTo(0, window.scrollY + rect.top - anchor.offsetFromTop);
      this.#lastRestoredScrollY = window.scrollY;
    } else if (anchor.liveRefresh && Number.isFinite(anchor.fallbackScrollY)) {
      window.scrollTo(0, anchor.fallbackScrollY);
      this.#lastRestoredScrollY = window.scrollY;
    }
  }

  #scrollAnchorRestoreKey(anchor) {
    if (!anchor) {
      return null;
    }

    return [
      anchor.postNumber,
      anchor.scrollY ?? "",
      anchor.offsetFromTop ?? "",
    ].join(":");
  }

  #saveStoredScrollAnchor(
    anchor,
    postNumber = this.args.postNumber,
    { writeSession = true } = {}
  ) {
    const key = this.#scrollAnchorKey(postNumber);
    this.#storedScrollAnchors[key] = anchor;

    if (!writeSession) {
      return;
    }

    try {
      sessionStorage.setItem(key, JSON.stringify(anchor));
    } catch {
      // Ignore storage failures; module-level in-memory cache still works.
    }
  }

  #loadStoredScrollAnchor(postNumber = this.args.postNumber) {
    const key = this.#scrollAnchorKey(postNumber);
    const cached = this.#storedScrollAnchors[key];
    if (cached) {
      return cached;
    }

    try {
      const value = sessionStorage.getItem(key);
      return value ? JSON.parse(value) : null;
    } catch {
      return null;
    }
  }

  #scrollAnchorKey(postNumber = this.args.postNumber) {
    const parts = [this.args.topic.id];
    if (this.args.sort) {
      parts.push(`s=${this.args.sort}`);
    }
    if (postNumber) {
      parts.push(`p=${postNumber}`);
    }
    if (this.args.contextNoAncestors) {
      parts.push("c=0");
    }
    return `nested-view-scroll:${parts.join(":")}`;
  }

  #stickyHeaderBottom() {
    const headerWrap = document.querySelector(".d-header-wrap");
    return Math.max(0, headerWrap?.getBoundingClientRect().bottom || 0);
  }

  #focusedPathKey(path) {
    return (path || [])
      .map((node) => `${node._renderKey || node.post?.id}:${node.post?.id}`)
      .join(":");
  }

  #pushURLForFocusedPath(path) {
    const postNumber = path.at(-1)?.post?.post_number || null;
    this.args.setFocusedPostNumber?.(postNumber, path);
    const url = this.#nestedURL(postNumber);

    if (this.#currentURLMatches(url)) {
      return;
    }

    DiscourseURL.pushState(url);
  }

  #replaceURLForFocusedPath(path) {
    const postNumber = path.at(-1)?.post?.post_number || null;
    this.args.setFocusedPostNumber?.(postNumber, path);
    const url = this.#nestedURL(postNumber);

    if (this.#currentURLMatches(url)) {
      return;
    }

    DiscourseURL.replaceState(url);
  }

  #registerFocusedPath(path) {
    path.forEach((node, index) => {
      const postNumber = node.post?.post_number;
      if (postNumber) {
        this.#focusedPathsByPostNumber.set(
          postNumber,
          path.slice(0, index + 1)
        );
      }
    });
  }

  #postNumberFromCurrentURL() {
    const path = withoutPrefix(window.location.pathname);
    const match = /^\/t\/[^/]+\/(\d+)(?:\/(\d+))?/.exec(path);
    if (!match || String(match[1]) !== String(this.args.topic.id)) {
      return undefined;
    }

    return match[2] ? Number(match[2]) : null;
  }

  #currentURLMatches(url) {
    const current = withoutPrefix(
      `${window.location.pathname}${window.location.search}`
    );
    const target = withoutPrefix(url);

    return current === target;
  }

  #clearTargetHighlight() {
    clearTimeout(this.#highlightTimer);
    this.#highlightTimer = null;
    this.#highlightedPost?.removeAttribute("data-highlighted");
    this.#highlightedPost = null;
  }

  #scheduleTargetScroll({ force = false } = {}) {
    if (!this.args.targetPostNumber || this.isMobileFocused) {
      return;
    }

    const scrollKey = this.targetScrollKey;
    if (!force && scrollKey === this.#lastScrollKey) {
      return;
    }

    this.#lastScrollKey = scrollKey;
    cancel(this.#nextTimer);
    cancel(this.#retryTimer);
    this.#clearTargetHighlight();
    this.#scrollAttempts = 0;
    this.#nextTimer = next(this, this.#scrollToTarget);
  }

  #scrollToTarget() {
    if (this.isDestroying) {
      return;
    }

    const postNumber =
      this.#pendingJumpPostNumber ?? this.args.targetPostNumber;
    if (!postNumber) {
      return;
    }

    const target = Array.from(
      document.querySelectorAll(
        `.nested-view [data-post-number="${postNumber}"]`
      )
    ).find((element) => !element.closest("[hidden]"));

    if (target) {
      this.#pendingJumpPostNumber = null;
      // Flush highlight removal so reusing this element starts a new animation.
      const rect = target.getBoundingClientRect();
      const postEl = target.closest(".nested-post");
      if (postEl) {
        // Glimmer owns the wrapper class and can overwrite it during rerenders.
        postEl.setAttribute("data-highlighted", "");
        this.#highlightedPost = postEl;
        this.#highlightTimer = setTimeout(
          () => this.#clearTargetHighlight(),
          2000
        );
      }

      const controls = document.querySelector(
        ".nested-view:not(.nested-context-view) > .nested-view__controls"
      );
      const banner = document.querySelector(
        ".nested-context-view > .nested-context-view__banner"
      );
      window.scrollTo({
        top:
          window.scrollY +
          rect.top -
          (this.header.headerOffset || 0) -
          (controls?.offsetHeight || 0) -
          (banner?.offsetHeight || 0),
        behavior: prefersReducedMotion() ? "auto" : "smooth",
      });
    } else if (this.#scrollAttempts < this.#maxScrollAttempts) {
      const cloakedPostNumber = this.#findCloakedTargetPostNumber(
        this.args.rootNodes,
        postNumber
      );
      const cloakedTarget =
        cloakedPostNumber != null
          ? document.querySelector(
              `.nested-view [data-cloaked-post-number="${cloakedPostNumber}"]`
            )
          : null;
      if (cloakedTarget) {
        cloakedTarget.scrollIntoView({ block: "center" });
      }
      this.#scrollAttempts++;
      this.#retryTimer = schedule("afterRender", this, this.#scrollToTarget);
    } else {
      this.#pendingJumpPostNumber = null;
    }
  }

  #findCloakedTargetPostNumber(nodes, targetPostNumber, seen = new Set()) {
    const topicId = this.args.topic?.id;
    for (const node of nodes || []) {
      if (!node?.post || seen.has(node.post.post_number)) {
        continue;
      }
      seen.add(node.post.post_number);

      if (node.post.post_number === targetPostNumber) {
        return node.post.post_number;
      }

      const cachedChildren =
        topicId != null
          ? this.args.fetchedChildrenCache?.get(
              `${topicId}:${node.post.post_number}`
            )?.childNodes
          : null;
      const children = cachedChildren || node.children;

      if (children?.length) {
        const found = this.#findCloakedTargetPostNumber(
          children,
          targetPostNumber,
          seen
        );
        if (found != null) {
          return this.viewportTracker.getCloakingData(node.post).active
            ? node.post.post_number
            : found;
        }
      }
    }

    return null;
  }

  #nestedURL(postNumber = null) {
    let path = `/t/${this.args.topic.slug}/${this.args.topic.id}`;
    if (postNumber) {
      path += `/${postNumber}`;
    }

    const params = new URLSearchParams();
    const defaultSort = this.siteSettings.nested_replies_default_sort || "top";
    if (this.args.sort && this.args.sort !== defaultSort) {
      params.set("sort", this.args.sort);
    }
    if (this.args.collapseReplies) {
      params.set("collapse_replies", "true");
    }

    const query = params.toString();
    return getURL(query ? `${path}?${query}` : path);
  }

  <template>
    <div class={{this.layoutClass}}>
      <div
        class={{this.viewClass}}
        data-topic-id={{@topic.id}}
        id="topic"
        {{didInsert this.scheduleTargetScroll}}
        {{didInsert this.restoreStoredScrollAnchor}}
        {{didUpdate this.scheduleTargetScroll @targetPostNumber @rootNodes}}
        {{didUpdate this.restoreUpdatedScrollAnchor @scrollAnchor}}
        {{didUpdate this.restoreUpdatedScrollAnchor @rootNodes}}
        {{didUpdate this.applyInitialFocusedPath @initialFocusedPath}}
        {{this.viewportTracker.setup
          eyeline=false
          headerOffset=this.header.headerOffset
          monotonic=false
          screenTrack=this.screenTrack
          topicId=@topic.id
        }}
      >
        <NestedHeader
          @buffered={{@buffered}}
          @cancelEditingTopic={{@cancelEditingTopic}}
          @canEditTags={{@canEditTags}}
          @editingTopic={{@editingTopic}}
          @finishedEditingTopic={{@finishedEditingTopic}}
          @minimumRequiredTags={{@minimumRequiredTags}}
          @showCategoryChooser={{@showCategoryChooser}}
          @startEditingTopic={{@startEditingTopic}}
          @topic={{@topic}}
          @topicCategoryChanged={{@topicCategoryChanged}}
          @topicTagsChanged={{@topicTagsChanged}}
        />

        <PluginOutlet
          @name="topic-above-post-stream"
          @outletArgs={{lazyHash model=@topic}}
        />

        {{#if this.isMobileFocused}}
          <div
            class={{this.mobileFocusClass}}
            {{didInsert this.scrollMobileFocusIntoContext}}
            {{didUpdate this.scrollMobileFocusIntoContext this.focusedPath}}
          >
            <button
              class="nested-view__mobile-focus-back"
              type="button"
              {{on "click" this.clearFocus}}
            >
              {{dIcon "chevron-left"}}
              <span>{{i18n "nested_replies.all_replies"}}</span>
            </button>

            {{#if this.ancestorPath.length}}
              <nav
                aria-label={{i18n "nested_replies.focused_path"}}
                class="nested-view__mobile-ancestors"
              >
                {{#each this.ancestorPath as |ancestorNode index|}}
                  <button
                    aria-label={{i18n
                      "nested_replies.return_to_branch"
                      username=ancestorNode.post.username
                    }}
                    class="nested-view__mobile-ancestor"
                    data-test-nested-mobile-ancestor={{ancestorNode.post.post_number}}
                    type="button"
                    {{on "click" (fn this.returnToAncestor index)}}
                  >
                    {{dIcon "chevron-left"}}
                    <span
                      aria-hidden="true"
                      class="nested-view__mobile-ancestor-avatar"
                    >
                      {{! PostAvatar renders a user link; keep this avatar non-interactive inside the ancestor button. }}
                      {{dAvatar
                        ancestorNode.post
                        imageSize="small"
                        hideTitle=true
                      }}
                    </span>
                    <span class="nested-view__mobile-ancestor-meta">
                      <span
                        class="nested-view__mobile-ancestor-username"
                      >{{ancestorNode.post.username}}</span>
                      <span class="nested-view__mobile-ancestor-excerpt">
                        {{postExcerpt ancestorNode.post}}
                      </span>
                    </span>
                  </button>
                {{/each}}
              </nav>
            {{/if}}

            {{#each this.focusedNodes key="post.id" as |focusedNode|}}
              <div class="nested-view__mobile-focused-branch">
                <NestedPost
                  @captureScrollAnchor={{this.captureScrollAnchor}}
                  @changeNotice={{@changeNotice}}
                  @changePostOwner={{@changePostOwner}}
                  @children={{focusedNode.children}}
                  @collapseFromDepth={{this.collapseFromDepth}}
                  @deletePost={{@deletePost}}
                  @depth={{0}}
                  @editPost={{@editPost}}
                  @expansionState={{@expansionState}}
                  @fetchedChildrenCache={{@fetchedChildrenCache}}
                  @focusPost={{this.focusPath}}
                  @forceExpanded={{true}}
                  @getCloakingData={{this.viewportTracker.getCloakingData}}
                  @grantBadge={{@grantBadge}}
                  @lockPost={{@lockPost}}
                  @multiSelect={{@multiSelect}}
                  @path={{this.ancestorPath}}
                  @permanentlyDeletePost={{@permanentlyDeletePost}}
                  @post={{focusedNode.post}}
                  @postSelected={{@postSelected}}
                  @precloakNodes={{this.precloakChildNodes}}
                  @rebakePost={{@rebakePost}}
                  @recoverPost={{@recoverPost}}
                  @registerPost={{this.viewportTracker.registerPost}}
                  @replyToPost={{@replyToPost}}
                  @scrollAnchor={{this.focusedPostScrollAnchor}}
                  @selectBelow={{@selectBelow}}
                  @selectReplies={{@selectReplies}}
                  @showFlags={{@showFlags}}
                  @showHistory={{@showHistory}}
                  @showPagePublish={{@showPagePublish}}
                  @sort={{@effectiveSort}}
                  @togglePostSelection={{@togglePostSelection}}
                  @togglePostType={{@togglePostType}}
                  @toggleWiki={{@toggleWiki}}
                  @topic={{@topic}}
                  @unhidePost={{@unhidePost}}
                  @unlockPost={{@unlockPost}}
                />
              </div>
            {{/each}}
          </div>
        {{else}}
          <NestedOp
            @changeNotice={{@changeNotice}}
            @changePostOwner={{@changePostOwner}}
            @deletePost={{@deletePost}}
            @editPost={{@editPost}}
            @grantBadge={{@grantBadge}}
            @lockPost={{@lockPost}}
            @multiSelect={{@multiSelect}}
            @permanentlyDeletePost={{@permanentlyDeletePost}}
            @post={{@opPost}}
            @postSelected={{@postSelected}}
            @rebakePost={{@rebakePost}}
            @recoverPost={{@recoverPost}}
            @registerPost={{this.viewportTracker.registerPost}}
            @replyToPost={{@replyToPost}}
            @selectBelow={{@selectBelow}}
            @selectReplies={{@selectReplies}}
            @showFlags={{@showFlags}}
            @showHistory={{@showHistory}}
            @showPagePublish={{@showPagePublish}}
            @showPostMenu={{true}}
            @togglePostSelection={{@togglePostSelection}}
            @togglePostType={{@togglePostType}}
            @toggleWiki={{@toggleWiki}}
            @topic={{@topic}}
            @unhidePost={{@unhidePost}}
            @unlockPost={{@unlockPost}}
          />

          {{#if this.currentUser}}
            <NestedTopicActions
              @showActivityLog={{if this.minimapEnabled @showActivityLog}}
              @topic={{@topic}}
            />
          {{else if (and this.minimapEnabled @topic.has_activity_log)}}
            {{! Anonymous footer buttons include a login reply button the nested view already has }}
            <div class="nested-view__topic-actions" id="topic-footer-buttons">
              <div class="topic-footer-main-buttons">
                <DButton
                  class="btn-default topic-footer-button activity-log"
                  id="topic-footer-button-activity-log"
                  @action={{@showActivityLog}}
                  @icon="clock-rotate-left"
                  @label="nested_replies.activity_log.link"
                  @title="nested_replies.activity_log.title"
                />
              </div>
            </div>
          {{/if}}

          {{! With a minimap, the desktop rail or the mobile drawer hosts sorting }}
          {{#unless this.hasMinimap}}
            <div class="nested-view__controls">
              <div class="nested-view__controls-left">
                <NestedSortSelector
                  @current={{@sort}}
                  @onChange={{@changeSort}}
                />
                {{#if
                  (and (not this.minimapEnabled) @topic.has_localized_content)
                }}
                  <TopicContentLanguagePreferences />
                {{/if}}
              </div>
              {{#if (and (not this.minimapEnabled) @topic.has_activity_log)}}
                <DButton
                  class="btn-flat nested-view__activity-link"
                  @action={{@showActivityLog}}
                  @label="nested_replies.activity_log.link"
                />
              {{/if}}
            </div>
          {{/unless}}

          {{#if this.showContextBanner}}
            <div class="nested-context-view__banner">
              <span class="nested-context-view__banner-icon">{{dIcon
                  "nested-thread"
                }}</span>
              <span class="nested-context-view__banner-text">{{i18n
                  "nested_replies.context.banner"
                }}</span>
              <div class="nested-context-view__nav">
                <DButton
                  class="btn-default btn-small nested-context-view__full-thread"
                  @action={{@viewFullThread}}
                  @icon="arrow-left"
                  @translatedLabel={{i18n
                    "nested_replies.context.view_full_topic"
                  }}
                />
                {{#if this.showParentContextLink}}
                  <DButton
                    class="btn-default btn-small nested-context-view__parent-context"
                    @action={{@viewParentContext}}
                    @icon="arrow-up"
                    @translatedLabel={{i18n
                      "nested_replies.context.view_parent_context"
                    }}
                  />
                {{/if}}
              </div>
            </div>
          {{/if}}

          {{#if (gt @newRootPostCount 0)}}
            <div class="nested-view__new-replies">
              <DButton
                class="btn-primary nested-view__new-replies-btn"
                @action={{@loadNewRoots}}
                @translatedLabel={{i18n
                  "nested_replies.new_replies"
                  count=@newRootPostCount
                }}
              />
            </div>
          {{/if}}

          <div class="nested-view__roots">
            {{! Keep the context chain mounted so its target can be scrolled to and highlighted. }}
            {{#each @rootNodes key="_renderKey" as |node index|}}
              <NestedPost
                @captureScrollAnchor={{this.captureScrollAnchor}}
                @changeNotice={{@changeNotice}}
                @changePostOwner={{@changePostOwner}}
                @children={{node.children}}
                @collapseFromDepth={{this.collapseFromDepth}}
                @deletePost={{@deletePost}}
                @depth={{0}}
                @editPost={{@editPost}}
                @expansionState={{@expansionState}}
                @fetchedChildrenCache={{@fetchedChildrenCache}}
                @focusPost={{this.focusPath}}
                @getCloakingData={{unless @contextMode this.getCloakingData}}
                @grantBadge={{@grantBadge}}
                @isPinned={{includes @pinnedPostIds node.post.id}}
                @lockPost={{@lockPost}}
                @multiSelect={{@multiSelect}}
                @path={{this.emptyPath}}
                @permanentlyDeletePost={{@permanentlyDeletePost}}
                @post={{node.post}}
                @postSelected={{@postSelected}}
                @precloakNodes={{unless @contextMode this.precloakChildNodes}}
                @rebakePost={{@rebakePost}}
                @recoverPost={{@recoverPost}}
                @registerPost={{this.viewportTracker.registerPost}}
                @replyToPost={{@replyToPost}}
                @scrollAnchor={{this.rootPostScrollAnchor}}
                @selectBelow={{@selectBelow}}
                @selectReplies={{@selectReplies}}
                @showFlags={{@showFlags}}
                @showHistory={{@showHistory}}
                @showPagePublish={{@showPagePublish}}
                @sort={{@effectiveSort}}
                @togglePostSelection={{@togglePostSelection}}
                @togglePostType={{@togglePostType}}
                @toggleWiki={{@toggleWiki}}
                @topic={{@topic}}
                @unhidePost={{@unhidePost}}
                @unlockPost={{@unlockPost}}
              />
              <PluginOutlet
                @name="nested-roots-between"
                @outletArgs={{lazyHash topic=@topic index=index}}
              />
            {{else}}
              <div class="nested-view__empty">
                {{i18n "nested_replies.no_replies"}}
              </div>
            {{/each}}
          </div>

          <DConditionalLoadingSpinner @condition={{@loadingMore}} />

          <DLoadMore
            @action={{@loadMoreRoots}}
            @enabled={{@hasMoreRoots}}
            @isLoading={{@loadingMore}}
          />
        {{/if}}

        <PluginOutlet
          @name="topic-footer-presence"
          @outletArgs={{lazyHash model=@topic}}
        />
        <PluginOutlet
          @name="topic-above-footer-buttons"
          @outletArgs={{lazyHash model=@topic}}
        />

        <PluginOutlet
          @name="topic-area-bottom"
          @outletArgs={{lazyHash model=@topic}}
        />

        {{#if (and (not this.isMobileFocused) (not this.showDesktopMinimap))}}
          <NestedFloatingActions
            @minimapLabel={{this.minimapPositionLabel}}
            @onOpenMinimap={{this.openMinimapDrawer}}
            @replyAction={{fn @replyToPost @opPost 0}}
            @showMinimapTrigger={{this.showMobileMinimapTrigger}}
            @topic={{@topic}}
          />
        {{/if}}

        {{#if (and (not this.isMobileFocused) (not @hasMoreRoots))}}
          <PluginOutlet
            @name="topic-above-suggested"
            @outletArgs={{lazyHash model=@topic}}
          />

          <MoreTopics @topic={{@topic}} />

          <PluginOutlet
            @name="topic-below-suggested"
            @outletArgs={{lazyHash model=@topic}}
          />
        {{/if}}

        <PluginOutlet
          @name="topic-navigation-bottom"
          @outletArgs={{lazyHash model=@topic}}
        />

      </div>

      {{#if this.hasMinimap}}
        <NestedTreeMinimap
          @collapseFromDepth={{this.collapseFromDepth}}
          @contextMode={{@contextMode}}
          @drawerMode={{not this.showDesktopMinimap}}
          @drawerOpen={{this.minimapDrawerOpen}}
          @expansionState={{@expansionState}}
          @fetchedChildrenCache={{@fetchedChildrenCache}}
          @hasMoreRoots={{@hasMoreRoots}}
          @loadMoreRoots={{@loadMoreRoots}}
          @onChangeSort={{@changeSort}}
          @onCloseDrawer={{this.closeMinimapDrawer}}
          @onJumpToPost={{this.jumpToMinimapPost}}
          @onPositionChange={{this.updateMinimapPositionLabel}}
          @pinnedPostIds={{@pinnedPostIds}}
          @replyAction={{fn @replyToPost @opPost 0}}
          @rootNodes={{@rootNodes}}
          @sort={{@sort}}
          @topic={{@topic}}
          @totalRootCount={{@totalRootCount}}
          @viewportTracker={{this.viewportTracker}}
        />
      {{/if}}
    </div>
  </template>
}
