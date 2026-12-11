import { tracked } from "@glimmer/tracking";
import { cancel, schedule } from "@ember/runloop";
import { trustHTML } from "@ember/template";
import { modifier } from "ember-modifier";
import discourseDebounce from "discourse/lib/debounce";
import { bind } from "discourse/lib/decorators";
import { isTesting } from "discourse/lib/environment";
import DiscourseURL from "discourse/lib/url";

/**
 * PostStreamViewportTracker
 * -----------------------
 *
 * This class implements a performance optimization system for the post stream by
 * tracking which posts are visible on screen and implementing a "cloaking" mechanism
 * that hides posts far from the viewport.
 *
 * How Cloaking Works:
 * -------------------
 * 1. Intersection Observers track which posts are visible in the viewport
 * 2. Posts that are far from the viewport (beyond the cloakOffset) are "cloaked"
 * 3. Cloaked posts are replaced with placeholder divs of the same height
 * 4. As the user scrolls, posts are dynamically uncloaked when they approach the viewport
 * 5. This significantly reduces DOM nodes and improves performance for long topics
 *
 * The system also tracks the current post being viewed using an "eyeline" - a
 * calculated position in the viewport that determines which post is considered current
 * and the percentage of the current post that is scrolled.
 */

// Debounce time for resize events in milliseconds
const RESIZE_DEBOUNCE_MS = 100;

// Debounce time for batching scroll events in milliseconds
const SCROLL_BATCH_INTERVAL_MS = 10;

// Factor to determine how far beyond viewport to keep posts uncloaked.
// A lower number implies that fewer posts are uncloaked at any given time, and as a consequence, the users will notice
// posts uncloaking more frequently as they scroll. On the other hand, big jumps will be rendered fast.
// A higher number implies that there will be more posts uncloaked. That reduces the frequency which users will notice
// uncloaking while scrolling. However, big jumps will need to rerender many posts, and that will be noticeable with the
// system feeling sluggish.
const SLACK_FACTOR = 1;

// Number of pixels of intersection required before a post is uncloaked when entering the visibility area.
// If a post intersects by at least the amount of pixels specified, it will be uncloaked even if the ratio
// threshold is not met
const UNCLOAKING_HYSTERESIS_THRESHOLD_PX = 5;

// Percentage of intersection required before a post is uncloaked when entering the visibility area.
// Post must have at least the specified ratio of its area intersecting to be uncloaked.
// Works together with pixel threshold - whichever condition is met first will trigger uncloaking
const UNCLOAKING_HYSTERESIS_RATIO = 0.05;

// Set to true to visualize the eyeline position with a red line
const DEBUG_EYELINE = false;

const UNCLOAKED_DATA = Object.freeze({ active: false });

/**
 * Cloaking state of a single post. Each post row reads only its own instance,
 * so a boundary change re-renders just the posts whose state flipped.
 */
class PostCloakingState {
  @tracked data;

  constructor(data) {
    this.data = data;
  }
}

// Global flag to enable/disable the cloaking mechanism
let cloakingEnabled = true;

/**
 * Globally disables the cloaking mechanism for all posts
 *
 * @returns {void}
 * @example
 * disableCloaking(); // Disables cloaking for testing
 */
export function disableCloaking() {
  cloakingEnabled = false;
}

/**
 * Globally re-enables the cloaking mechanism for all posts
 *
 * @returns {void}
 */
export function enableCloaking() {
  cloakingEnabled = true;
}

// Dictionary containing the set of post IDs that should never be cloaked.
// The topicId is used to clear the set when the topic changes.
const cloakingPrevented = { topicId: null, posts: new Set() };

/**
 * Prevents a specific post from being cloaked
 * Useful for posts that need to remain visible regardless of scroll position because removing
 * the DOM nodes can cause side effects, e.g., a video playing
 *
 * @param {number} postId - The ID of the post to prevent from cloaking
 * @param {boolean} [prevent=true] - Whether to prevent cloaking (true) or allow it (false)
 * @returns {void}
 * @example
 * preventCloaking(123, true); // Prevents post 123 from being cloaked
 * preventCloaking(123, false); // Allows post 123 to be cloaked again
 */
export function preventCloaking(postId, prevent = true) {
  if (prevent) {
    cloakingPrevented.posts.add(postId);
  } else {
    cloakingPrevented.posts.delete(postId);
  }
}

/**
 * A WeakMap storing post models for DOM elements.
 * Maps elements in the post stream to their corresponding post models.
 * Uses WeakMap to avoid memory leaks when elements are removed from the DOM.
 *
 * @type {WeakMap<HTMLElement, Object>}
 */
const elementsToPost = new WeakMap();

/**
 * PostStreamViewportTracker manages viewport tracking and cloaking for post streams.
 * This class provides performance optimization by tracking visible posts and implementing
 * a cloaking mechanism that replaces off-screen posts with placeholder elements.
 */
export default class PostStreamViewportTracker {
  scrollContainer = null;

  /**
   * Reference to the bottom boundary element used for eyeline calculations
   * @type {HTMLElement|null}
   * @private
   */
  #bottomBoundaryElement;

  /**
   * Distance beyond viewport to keep posts uncloaked (calculated from viewport height)
   * @type {number}
   * @private
   */
  #cloakOffset;

  /**
   * The minimum post number to keep uncloaked
   * @type {number}
   * @private
   */
  #cloakAbove = 0;

  /**
   * The maximum post number to keep uncloaked
   * @type {number}
   * @private
   */
  #cloakBelow = 0;

  /**
   * Map of post IDs to the data returned by `getCloakingData` while they are cloaked.
   * The style preserves the measured size to maintain the scroll position.
   * @type {Map<number, Readonly<{ active: true, style: import("@ember/template").TrustedHTML }>>}
   * @private
   */
  #cloakedPostsData = new Map();

  /**
   * ID of the animation frame scheduled to update the cloaking states
   * @type {number|null}
   * @private
   */
  #cloakingFrame = null;

  /**
   * Tracked cloaking state of each post model read through `getCloakingData`
   * @type {WeakMap<Object, PostCloakingState>}
   * @private
   */
  #cloakingStates = new WeakMap();

  /**
   * IntersectionObserver that tracks which posts should be cloaked/uncloaked
   * @type {IntersectionObserver|null}
   * @private
   */
  #cloakingObserver;

  /**
   * Callback function to notify when the current post changes
   * @type {Function|null}
   * @private
   */
  #currentPostChanged;

  /**
   * Reference to the DOM element of the current post being viewed
   * @type {HTMLElement|null}
   * @private
   */
  #currentPostElement;

  /**
   * Whether eyeline tracking (current post, scroll position, URL updates) is enabled.
   * When false, only cloaking and screen tracking are active.
   * @type {boolean}
   * @private
   */
  #eyeline = true;

  /**
   * Whether posts are ordered monotonically by post_number (true for flat topic streams).
   * When false (e.g. nested replies sorted by top/hot/new), cloaking uses exact observer
   * membership rather than a min..max post_number range.
   * @type {boolean}
   * @private
   */
  #monotonic = true;

  /**
   * Recorded pixel heights by post ID for cloaked/pre-cloaked posts, allowing
   * cache snapshots to preserve exact root heights without forcing layout reads.
   * @type {Map<number, number>}
   * @private
   */
  #cloakedHeights = new Map();

  /**
   * Callback function to notify when the scroll position within the current post changes
   * @type {Function|null}
   * @private
   */
  #currentPostScrolled;

  /**
   * Debug element used to visualize the eyeline position
   * @type {HTMLElement|null}
   * @private
   */
  #eyelineDebugElement;

  /**
   * Offset from the top of the viewport for the site header
   * Used in calculations to determine visible posts
   * @type {number}
   * @private
   */
  #headerOffset;

  /**
   * Set of posts' DOM nodes being observed by the intersection observers
   * @type {Set<HTMLElement>}
   * @private
   */
  #observedPostElements = new Set();

  /**
   * Subset of #observedPostElements that are viewport-only (trackOnly=true).
   * These elements are NOT registered with the cloaking observer.
   * @type {Set<HTMLElement>}
   * @private
   */
  #trackOnlyElements = new Set();

  /**
   * Map of post numbers to their post models and DOM elements that are currently on screen
   * Used to track which posts are visible in the viewport for eyeline calculations and screen tracking
   * @type {Record<number, {post: import("discourse/models/post").default, element: HTMLElement}>}
   * @private
   */
  #postsOnScreen = {};

  /**
   * Map to store scheduled/debounced timers for various tracker functions
   * Used to track and cancel pending timers when the component is destroyed
   * @type {Map<Function, number>}
   * @private
   */
  #scheduledTimers = new Map();

  /**
   * Reference to the screen track service for tracking post visibility
   * @type {Object|null}
   * @private
   */
  #screenTrackService;

  /**
   * Set of post numbers that are currently uncloaked (visible or near viewport)
   * @type {Set<number>}
   * @private
   */
  #uncloakedPostNumbers = new Set();

  /**
   * IntersectionObserver that tracks which posts are visible in the viewport
   * @type {IntersectionObserver|null}
   * @private
   */
  #viewportObserver;

  /**
   * Reference to the wrapper element containing all posts
   * @type {HTMLElement|null}
   * @private
   */
  #wrapperElement;

  /**
   * Ember modifier that registers the bottom boundary element for eyeline calculations
   * This element marks the end of the post stream and is used to determine the eyeline position
   *
   * @type {Modifier}
   * @param {HTMLElement} element - The element to register as the bottom boundary
   * @param {Array} _ - Modifier positional params (unused)
   * @param {Object} trackedArgs - Additional tracked arguments that trigger cleanup when changed
   * @returns {Function} Cleanup function that removes the reference when the element is destroyed
   * @private
   */
  #registerBottomBoundary = modifier((element, _, trackedArgs) => {
    this.#bottomBoundaryElement = element;

    // Consume the remaining properties to track them and run the cleanup functions when their values change
    // https://github.com/emberjs/ember.js/issues/19277
    trackedArgs && Object.values(trackedArgs);

    // clean-up
    return () => {
      this.#bottomBoundaryElement = null;
    };
  });

  /**
   * Ember modifier that registers a post element for tracking
   * Attaches the post model to the element and adds it to the intersection observers
   *
   * @type {Modifier}
   * @param {HTMLElement} element - The post element to register
   * @param {Array} [post] - Array containing the post model associated with the element
   * @param {Object} [options] - Named arguments
   * @param {boolean} [options.trackOnly=false] - When true, only register with the
   *   viewport observer for screen-time tracking. Skip the cloaking observer so this
   *   element's height is not used for cloaking decisions. Useful for child post
   *   articles inside a subtree whose root wrapper already handles cloaking.
   * @returns {Function} Cleanup function that removes observers when the element is destroyed
   * @private
   */
  #registerPost = modifier((element, [post], { trackOnly = false } = {}) => {
    elementsToPost.set(element, post);

    if (!this.#observedPostElements.has(element)) {
      this.#observedPostElements.add(element);
      if (trackOnly) {
        this.#trackOnlyElements.add(element);
      } else {
        this.#cloakingObserver?.observe(element);
      }
      this.#viewportObserver?.observe(element);
    }

    // clean-up
    return () => {
      elementsToPost.delete(element);

      if (this.#observedPostElements.has(element)) {
        this.#observedPostElements.delete(element);
        this.#trackOnlyElements.delete(element);
        if (!trackOnly) {
          this.#cloakingObserver?.unobserve(element);
          if (!this.#monotonic && post) {
            this.#uncloakedPostNumbers.delete(post.post_number);
            this.#cloakingStates.delete(post);
          }
        }
        this.#viewportObserver?.unobserve(element);
      }

      if (post && this.#postsOnScreen[post.post_number]?.element === element) {
        delete this.#postsOnScreen[post.post_number];
      }
    };
  });

  /**
   * Main setup modifier that initializes the scroll tracker
   * Sets up event listeners, intersection observers, and initializes tracking
   *
   * @type {Modifier}
   * @param {HTMLElement} element - The wrapper element containing all posts
   * @param {Array} _ - Modifier positional params (unused)
   * @param {Object} options - Named arguments for the modifier
   * @param {Function} options.currentPostChanged - Callback when current post changes
   * @param {Function} options.currentPostScrolled - Callback when scroll position within current post changes
   * @param {number} options.headerOffset - Offset from top of viewport for site header
   * @param {Object} options.screenTrack - Screen tracking service
   * @param {number} options.topicId - ID of the current topic
   * @param {Object} options.trackedArgs - Additional tracked arguments that trigger cleanup when changed
   * @returns {Function} Cleanup function that removes observers, event listeners and clears state
   * @private
   */
  #setup = modifier(
    (
      element,
      _,
      {
        currentPostChanged,
        currentPostScrolled,
        eyeline = true,
        headerOffset,
        monotonic,
        screenTrack,
        topicId,
        ...trackedArgs
      }
    ) => {
      this.#wrapperElement = element;
      const updateScrollContainer = () => {
        this.scrollContainer = element.hasAttribute(
          "data-post-stream-scroll-root"
        )
          ? element
          : null;
      };
      updateScrollContainer();
      const changeScrollRoot = () => {
        updateScrollContainer();
        this.#resetViewportObservers();
        if (eyeline) {
          this.onScroll();
        }
      };
      element.addEventListener("post-stream:scroll-root", changeScrollRoot);
      if (eyeline) {
        element.addEventListener("scroll", this.onScroll, { passive: true });
      }
      this.#eyeline = eyeline;
      if (monotonic !== undefined) {
        this.#monotonic = monotonic;
      }

      this.#headerOffset = headerOffset;
      this.#screenTrackService = screenTrack;

      if (this.#eyeline) {
        this.#currentPostChanged = currentPostChanged;
        this.#currentPostScrolled = currentPostScrolled;
      }

      this.#updateCloakOffset();

      // intersection observers
      this.#resetViewportObservers();

      if (this.#eyeline) {
        this.#setupEventListeners();
        this.#setupEyelineDebugElement();

        schedule("afterRender", () => {
          this.#scrollTriggered(true);
        });
      }

      // clear the list of posts with cloaking prevented when the topic changes
      if (cloakingPrevented.topicId !== topicId) {
        cloakingPrevented.topicId = topicId;
        cloakingPrevented.posts.clear();
      }

      // consume the remaining properties to track them and run the cleanup functions when their values change
      // https://github.com/emberjs/ember.js/issues/19277
      trackedArgs && Object.values(trackedArgs);

      // cleanup
      return () => {
        element.removeEventListener(
          "post-stream:scroll-root",
          changeScrollRoot
        );
        element.removeEventListener("scroll", this.onScroll);
        // clear observers
        this.#cloakingObserver?.disconnect();
        this.#viewportObserver?.disconnect();
        this.#cancelCloakingFrame();

        if (this.#eyeline) {
          this.#setupEventListeners(false);
          this.#setupEyelineDebugElement(false);
        }

        // clear collections
        this.#cloakedPostsData.clear();
        this.#cloakedHeights.clear();
        this.#postsOnScreen = {};
        this.#uncloakedPostNumbers.clear();

        this.scrollContainer = null;
        // clear instance properties
        this.#currentPostElement = null;
      };
    }
  );

  constructor({ monotonic = true } = {}) {
    this.#monotonic = monotonic;
  }

  /**
   * Returns a map of post numbers to their post models and DOM elements that are currently on screen
   * @returns {Record<number, {post: import("discourse/models/post").default, element: HTMLElement}>} Map of visible posts
   */
  get postsOnScreen() {
    return this.#postsOnScreen;
  }

  /**
   * Returns the modifier for registering the bottom boundary element
   * @returns {Modifier} The bottom boundary registration modifier
   */
  get registerBottomBoundary() {
    return this.#registerBottomBoundary;
  }

  /**
   * Returns the modifier for registering post elements
   * @returns {Modifier} The post registration modifier
   */
  get registerPost() {
    return this.#registerPost;
  }

  /**
   * Returns the main setup modifier
   * @returns {Modifier} The setup modifier
   */
  get setup() {
    return this.#setup;
  }

  /**
   * Gets the testing wrapper element for test environment
   * @private
   * @returns {HTMLElement} The ember-testing container element
   */
  get #testWrapperElement() {
    return document.getElementById("ember-testing");
  }

  /**
   * Gets the total document height, accounting for test environment
   * @private
   * @returns {number} The total scrollable height of the document
   */
  get #documentHeight() {
    return isTesting()
      ? this.#testWrapperElement.scrollHeight
      : Math.max(
          document.body.scrollHeight,
          document.documentElement.scrollHeight
        );
  }

  /**
   * Gets the viewport height, accounting for test environment
   * @private
   * @returns {number} The height of the viewport
   */
  get #viewportHeight() {
    return isTesting()
      ? this.#testWrapperElement.offsetHeight
      : window.innerHeight;
  }

  /**
   * Gets the current scroll position, accounting for test environment
   * @private
   * @returns {number} The current vertical scroll position
   */
  get #scrollPosition() {
    return isTesting() ? this.#testWrapperElement.scrollTop : window.scrollY;
  }

  /**
   * Gets the top boundary position for post visibility calculations
   * In production, accounts for header offset if the wrapper element top is less than header offset
   * @private
   * @returns {number} The top boundary position in viewport coordinates
   */
  get #topBoundary() {
    return isTesting()
      ? this.#wrapperElement.getBoundingClientRect().top
      : Math.max(
          this.#headerOffset,
          this.#wrapperElement.getBoundingClientRect().top
        ) + 1;
  }

  /**
   * Cleans up resources when the tracker is destroyed
   * Disconnects intersection observers and clears DOM references
   * @returns {void}
   */
  destroy() {
    // cancel scheduled timers
    for (const timer of this.#scheduledTimers.values()) {
      cancel(timer);
    }
    this.#cancelCloakingFrame();

    // disconnect the intersection observers
    this.#viewportObserver?.disconnect();
    this.#cloakingObserver?.disconnect();

    // clear DOM references
    this.#observedPostElements.clear();
    this.#trackOnlyElements.clear();

    // clear the set of posts with cloaking prevented
    cloakingPrevented.topicId = null;
    cloakingPrevented.posts.clear();
  }

  /**
   * Seeds a post's initial cloaked placeholder height before initial mount so
   * off-screen subtrees do not have to mount, decorate, and immediately tear down.
   * If the placeholder intersects the cloaking area, the IntersectionObserver
   * uncloaks it on the first callback.
   *
   * @param {import("discourse/models/post").default | null | undefined} post
   * @param {number} estimatedHeightPx
   * @returns {void}
   */
  precloakPost(post, estimatedHeightPx) {
    if (
      !cloakingEnabled ||
      !post ||
      cloakingPrevented.posts.has(post.id) ||
      this.#cloakingStates.has(post) ||
      this.#uncloakedPostNumbers.has(post.post_number) ||
      this.#cloakedPostsData.has(post.id)
    ) {
      return;
    }

    const height = Math.max(
      48,
      Math.round(this.#cloakedHeights.get(post.id) ?? estimatedHeightPx)
    );
    const style =
      `height:${height}px !important;` + "box-sizing: border-box !important;";

    this.#cloakedHeights.set(post.id, height);
    this.#cloakedPostsData.set(
      post.id,
      Object.freeze({ active: true, style: trustHTML(style) })
    );
  }

  /**
   * Returns measured or cloaked pixel heights for observed cloakable posts.
   *
   * @returns {Record<number, number>}
   */
  captureCloakedAndMeasuredHeights() {
    const heights = Object.create(null);

    for (const [postId, height] of this.#cloakedHeights) {
      if (height > 0) {
        heights[postId] = Math.round(height);
      }
    }

    for (const element of this.#observedPostElements) {
      if (this.#trackOnlyElements.has(element)) {
        continue;
      }

      const post = elementsToPost.get(element);
      if (!post?.id) {
        continue;
      }

      const state = this.#cloakingStates.get(post);
      if (state?.data?.active && this.#cloakedHeights.has(post.id)) {
        heights[post.id] = Math.round(this.#cloakedHeights.get(post.id));
      } else {
        const height = element.getBoundingClientRect().height;
        if (height > 0) {
          heights[post.id] = Math.round(height);
        }
      }
    }

    return heights;
  }

  /**
   * Returns the cloaking state of a post, with the style that preserves its size when cloaked.
   * The style is kept for one more frame after the post is uncloaked.
   * The value is tracked per post: it only changes when that post is cloaked or uncloaked.
   *
   * @param {import("discourse/models/post").default | null | undefined} post - The post model
   * @returns {{ active: boolean, style?: import("@ember/template").TrustedHTML }} Object with active boolean and optional style
   */
  @bind
  getCloakingData(post) {
    if (!cloakingEnabled || !post) {
      return UNCLOAKED_DATA;
    }

    let state = this.#cloakingStates.get(post);
    if (!state) {
      state = new PostCloakingState(this.#computeCloakingData(post));
      this.#cloakingStates.set(post, state);
    }

    return state.data;
  }

  /**
   * Intersection observer callback for tracking which posts should be cloaked
   * Updates the cloaking state based on post visibility
   *
   * @param {IntersectionObserverEntry} entry - The intersection observer entry
   * @returns {void}
   */
  @bind
  trackCloakedPosts(entry) {
    const { target, isIntersecting, intersectionRect, intersectionRatio } =
      entry;
    const post = elementsToPost.get(target);

    if (!post) {
      return;
    }

    const postNumber = post.post_number;

    if (isIntersecting) {
      // Uncloaks a post if either: 1) it has a significant portion (UNCLOAKING_HYSTERESIS_RATIO)
      // visible and at least 1px height intersection, or 2) it intersects by at least
      // UNCLOAKING_HYSTERESIS_THRESHOLD_PX pixels height-wise. This dual-condition hysteresis
      // prevents rapid cloaking/uncloaking causing layout shifts and flickering when posts are near visibility
      // thresholds.
      if (
        (intersectionRect.height >= 1 &&
          intersectionRatio >= UNCLOAKING_HYSTERESIS_RATIO) ||
        intersectionRect.height >= UNCLOAKING_HYSTERESIS_THRESHOLD_PX
      ) {
        // entering the visibility area
        this.#uncloakedPostNumbers.add(postNumber);
        this.#cloakedPostsData.delete(post.id);
      }
    } else {
      // If the post is already actively cloaked in the DOM, keep its stored placeholder
      // height instead of re-measuring the placeholder box on observer resets.
      const existingData = this.#cloakedPostsData.get(post.id);
      const alreadyCloaked =
        this.#cloakingStates.get(post)?.data?.active && existingData?.active;

      if (!alreadyCloaked) {
        // saves the current post height to prevent jumps while scrolling with existing cloaked posts
        // we are using `getBoundingClientRect().height` because the element height is a floating number and
        // `element.offsetHeight` returns an integer, which causes rounding error issues in the post tracking
        // `getBoundingClientRect()` also ensures that the padding/border were considered.
        // Since the measured height includes them, the box-model needs to be border-box.
        const measuredHeight = target.getBoundingClientRect().height;
        if (measuredHeight <= 0) {
          // Element is hidden via CSS (e.g. inside a collapsed ancestor) or detached;
          // avoid recording a 0px placeholder height or cloaking a hidden subtree.
          return;
        }

        const style =
          `height:${measuredHeight}px !important;` +
          `margin:${getComputedStyle(target).margin} !important;` +
          "box-sizing: border-box !important;";

        this.#cloakedHeights.set(post.id, measuredHeight);

        // keeping the same object while the size is unchanged prevents the post from being rerendered
        if (existingData?.style.toString() !== style) {
          this.#cloakedPostsData.set(
            post.id,
            Object.freeze({ active: true, style: trustHTML(style) })
          );
        }
      }

      // entering the cloaking area
      this.#uncloakedPostNumbers.delete(postNumber);
    }

    // update the cloaking boundaries
    this.#scheduledTimers.set(
      this.#updateCloakBoundaries,
      discourseDebounce(
        this,
        this.#updateCloakBoundaries,
        SCROLL_BATCH_INTERVAL_MS
      )
    );
  }

  /**
   * Intersection observer callback for tracking which posts are visible in the viewport
   * Updates the postsOnScreen map, triggers screen tracking updates, and calls the scroll handler
   * to update the current post and eyeline position
   *
   * @param {IntersectionObserverEntry} entry - The intersection observer entry
   * @returns {void}
   */
  @bind
  trackVisiblePosts(entry) {
    const { target, isIntersecting } = entry;
    const post = elementsToPost.get(target);

    if (isIntersecting) {
      // entered the viewport
      this.#postsOnScreen[post.post_number] = { post, element: target };
    } else {
      // exited the viewport
      delete this.#postsOnScreen[post.post_number];
    }

    // update the screen tracking information
    this.#scheduledTimers.set(
      this.#updateScreenTracking,
      discourseDebounce(
        this,
        this.#updateScreenTracking,
        SCROLL_BATCH_INTERVAL_MS
      )
    );

    if (this.#eyeline) {
      this.#scrollTriggered();
    }
  }

  /**
   * Event handler for scroll events
   * Debounces scroll events to avoid performance issues
   * @returns {void}
   */
  @bind
  onScroll() {
    this.#scheduledTimers.set(
      this.#scrollTriggered,
      discourseDebounce(this, this.#scrollTriggered, SCROLL_BATCH_INTERVAL_MS)
    );
  }

  /**
   * Event handler for window resize events
   * Debounces resize events and updates cloaking boundaries
   *
   * @param {Event} event - The resize event
   * @returns {void}
   */
  @bind
  onWindowResize(event) {
    this.#scheduledTimers.set(
      this.#windowResizeTriggered,
      discourseDebounce(
        this,
        this.#windowResizeTriggered,
        event,
        RESIZE_DEBOUNCE_MS
      )
    );
  }

  /**
   * Calculates the position of the "eyeline" - the horizontal line in the viewport
   * that determines which post is considered the current post
   *
   * The eyeline position is dynamically calculated based on scroll position and
   * moves from the top of the viewport (when at the beginning of the topic)
   * to the bottom of the viewport (when at the end of the topic)
   *
   * @private
   * @returns {number} The vertical offset of the eyeline in viewport coordinates
   */
  #calculateEyelineViewportOffset() {
    const container = this.scrollContainer;
    if (container) {
      const { top, height } = container.getBoundingClientRect();
      const range = container.scrollHeight - container.clientHeight;
      const progress =
        range > 0 ? Math.min(1, Math.max(0, container.scrollTop / range)) : 0;
      return top + 1 + progress * Math.max(0, height - 2);
    }

    // Get viewport and scroll data
    const viewportHeight = this.#viewportHeight;
    const scrollPosition = this.#scrollPosition;
    const documentHeight = this.#documentHeight;

    // Calculate boundaries
    const topBoundary = this.#topBoundary;
    const bottomBoundary =
      this.#bottomBoundaryElement?.getBoundingClientRect()?.top ??
      viewportHeight;

    // Calculate distance from topic bottom to document bottom
    const topicBottomAbsolute = bottomBoundary + scrollPosition;
    const distanceToBottom = documentHeight - topicBottomAbsolute;

    // Calculate scroll area and progress
    const scrollableArea = Math.min(
      viewportHeight,
      distanceToBottom,
      documentHeight - viewportHeight
    );
    const remainingScroll = documentHeight - viewportHeight - scrollPosition;
    const progress =
      scrollableArea > 0
        ? 1 - Math.min(1, Math.max(0, remainingScroll / scrollableArea))
        : 1;

    // Return interpolated position between boundaries based on progress
    return topBoundary + progress * (bottomBoundary - topBoundary);
  }

  /**
   * Cancels the animation frame scheduled to update the cloaking states
   *
   * @private
   * @returns {void}
   */
  #cancelCloakingFrame() {
    if (this.#cloakingFrame !== null) {
      cancelAnimationFrame(this.#cloakingFrame);
      this.#cloakingFrame = null;
    }
  }

  /**
   * Determines if a post should be cloaked based on its position relative to the cloaking boundaries
   *
   * @private
   * @param {import("discourse/models/post").default} post - The post model
   * @returns {{ active: boolean, style?: import("@ember/template").TrustedHTML }} The cloaking data
   */
  #computeCloakingData(post) {
    if (
      cloakingPrevented.posts.has(post.id) ||
      this.#postsOnScreen[post.post_number] ||
      (this.#monotonic
        ? post.post_number >= this.#cloakAbove &&
          post.post_number <= this.#cloakBelow
        : this.#uncloakedPostNumbers.has(post.post_number))
    ) {
      return UNCLOAKED_DATA;
    }

    return this.#cloakedPostsData.get(post.id) ?? UNCLOAKED_DATA;
  }

  /**
   * Notifies the parent component that the current post has changed
   *
   * @private
   * @param {Object} event - Event data containing the new current post
   * @returns {void}
   */
  #currentPostWasChanged(event) {
    this.#currentPostChanged(event);
  }

  /**
   * Notifies the parent component about scroll position changes within the current post
   * Only triggers if the element matches the current post element
   *
   * @private
   * @param {Object} params - Parameters containing element and scroll data
   * @param {HTMLElement} params.element - The post element
   * @returns {void}
   */
  #currentPostWasScrolled({ element, ...event }) {
    if (element !== this.#currentPostElement) {
      return;
    }

    this.#currentPostScrolled(event);
  }

  /**
   * Finds the post that contains the eyeline position and updates the current post
   * Also calculates the percentage scrolled within that post
   *
   * @private
   * @param {number} eyeLineOffset - The vertical position of the eyeline
   * @returns {void}
   */
  #findPostMatchingEyeline(eyeLineOffset) {
    let target, percentScrolled;

    // Get target elements from posts currently visible on screen
    let targetElements = Object.values(this.#postsOnScreen).map(
      (post) => post.element
    );

    // If no posts are visible on screen, fall back to all observed post elements
    if (!targetElements.length) {
      targetElements = this.#observedPostElements;
    }

    for (const element of targetElements) {
      const { top, bottom } = element.getBoundingClientRect();

      if (eyeLineOffset >= top && eyeLineOffset <= bottom) {
        target = element;
        percentScrolled = (eyeLineOffset - top) / (bottom - top);
        break;
      }
    }

    if (target) {
      this.#updateCurrentPost(target);
      this.#currentPostWasScrolled({
        element: target,
        percent: percentScrolled,
      });
    }
  }

  /**
   * Creates a new IntersectionObserver with the specified callback and options
   *
   * @private
   * @param {Function} callback - The function to call when intersection changes
   * @param {Object} options - Observer configuration options
   * @param {string} options.rootMargin - Margin around the root element
   * @param {Array<number>} options.threshold - Intersection thresholds
   * @returns {IntersectionObserver} The initialized observer
   */
  #initializeObserver(callback, { rootMargin, threshold }) {
    return new IntersectionObserver(
      (entries) => {
        entries.forEach(callback);
      },
      // Explicitly specifying the root as `document` is important.
      // Otherwise, the root margin won't be respected correctly
      { threshold, rootMargin, root: this.scrollContainer ?? document }
    );
  }

  /**
   * Resets and reinitializes the viewport observers
   * Creates two observers:
   * 1. cloakingObserver - tracks which posts should be cloaked/uncloaked
   * 2. viewportObserver - tracks which posts are visible in the viewport
   * @private
   * @returns {void}
   */
  #resetViewportObservers() {
    this.#cloakingObserver?.disconnect();
    this.#viewportObserver?.disconnect();

    const headerMargin = this.scrollContainer ? 0 : this.#headerOffset * -1;

    this.#cloakingObserver = this.#initializeObserver(this.trackCloakedPosts, {
      rootMargin: `${this.#cloakOffset}px 0px`,
      // Adding UNCLOAKING_HYSTERESIS_RATIO provides a threshold between completely cloaked (0) and fully visible (1)
      // states. Without this threshold, the intersection observer would only trigger when the element entered or exited
      // the cloaking viewport. The values are clamped between 0 and 1.
      threshold: Array.from(new Set([0, UNCLOAKING_HYSTERESIS_RATIO, 1]))
        .map((n) => Math.max(0, Math.min(n, 1)))
        .sort(),
    });
    this.#viewportObserver = this.#initializeObserver(this.trackVisiblePosts, {
      rootMargin: `${headerMargin}px 0px 0px 0px`,
      threshold: [0, 1],
    });

    for (const element of this.#observedPostElements) {
      if (!this.#trackOnlyElements.has(element)) {
        this.#cloakingObserver.observe(element);
      }
      this.#viewportObserver.observe(element);
    }
  }

  /**
   * Sets up or removes event listeners for scroll and resize events
   * Also handles page show events for back-forward cache
   *
   * @private
   * @param {boolean} [addListeners=true] - Whether to add (true) or remove (false) listeners
   * @returns {void}
   */
  #setupEventListeners(addListeners = true) {
    if (!addListeners) {
      window.removeEventListener("resize", this.onWindowResize);
      window.removeEventListener("scroll", this.onScroll);

      window.onpageshow = null;

      return;
    }

    const opts = {
      passive: true,
    };

    window.addEventListener("resize", this.onWindowResize, opts);
    window.addEventListener("scroll", this.onScroll, opts);

    // restore scroll position on browsers with aggressive BFCaches (like Safari)
    window.onpageshow = function (event) {
      if (event.persisted) {
        DiscourseURL.routeTo(this.location.pathname);
      }
    };
  }

  /**
   * Creates or removes the debug element that visualizes the eyeline position
   * Only active when DEBUG_EYELINE is true
   *
   * @private
   * @param {boolean} [addElement=true] - Whether to add (true) or remove (false) the debug element
   * @returns {void}
   */
  #setupEyelineDebugElement(addElement = true) {
    if (DEBUG_EYELINE) {
      if (!addElement) {
        this.#eyelineDebugElement.remove();

        return;
      }

      this.#eyelineDebugElement = document.createElement("div");
      this.#eyelineDebugElement.classList.add("post-stream__bottom-eyeline");
      document.body.prepend(this.#eyelineDebugElement);
    }
  }

  /**
   * Handles scroll events by calculating the new eyeline position and finding the post that matches that position.
   * The eyeline position determines which post is considered current based on the scroll position.
   *
   * When called, this method:
   * 1. Calculates the current eyeline position in the viewport
   * 2. Updates post tracking to find the current visible post at that position
   * 3. Updates the debug visual element if DEBUG_EYELINE is enabled
   *
   * @private
   * @param {boolean} [immediate=false] - If true, processes the eyeline updates synchronously instead of debounced
   * @returns {void}
   */
  #scrollTriggered(immediate = false) {
    const eyelineOffset = this.#calculateEyelineViewportOffset();

    if (immediate) {
      this.#findPostMatchingEyeline(eyelineOffset);
    } else {
      this.#scheduledTimers.set(
        this.#findPostMatchingEyeline,
        discourseDebounce(
          this,
          this.#findPostMatchingEyeline,
          eyelineOffset,
          SCROLL_BATCH_INTERVAL_MS
        )
      );
    }

    if (DEBUG_EYELINE) {
      this.#updateEyelineDebugElementPosition(eyelineOffset);
    }
  }

  /**
   * Updates the cloaking boundaries based on which posts are currently uncloaked
   * Finds the minimum and maximum post numbers that should remain uncloaked
   * and schedules an update of the cloaking state of the posts
   * @private
   * @returns {void}
   */
  #updateCloakBoundaries() {
    if (this.#monotonic) {
      const uncloakedPostNumbers = Array.from(this.#uncloakedPostNumbers);

      let above = uncloakedPostNumbers[0] || 0;
      let below = above;

      for (let i = 1; i < uncloakedPostNumbers.length; i++) {
        const postNumber = uncloakedPostNumbers[i];
        above = Math.min(postNumber, above);
        below = Math.max(postNumber, below);
      }

      this.#cloakAbove = above;
      this.#cloakBelow = below;
    }

    // requesting an animation frame to update the cloaking states prevents Chrome from logging
    // [Violation] 'setTimeout' handler took <N>ms when scrolling fast
    this.#scheduleCloakingStatesUpdate();
  }

  /**
   * Schedules an update of the cloaking states for the next animation frame
   *
   * @private
   * @returns {void}
   */
  #scheduleCloakingStatesUpdate() {
    this.#cloakingFrame ??= requestAnimationFrame(() => {
      this.#cloakingFrame = null;
      this.#updateCloakingStates();
    });
  }

  /**
   * Updates the tracked cloaking state of the posts whose state changed
   *
   * @private
   * @returns {void}
   */
  #updateCloakingStates() {
    for (const element of this.#observedPostElements) {
      if (this.#trackOnlyElements.has(element)) {
        continue;
      }

      const post = elementsToPost.get(element);
      const state = post && this.#cloakingStates.get(post);

      if (!state) {
        continue;
      }

      const data = this.#computeCloakingData(post);
      if (state.data === data) {
        continue;
      }

      if (state.data.active && !data.active) {
        // Safari can lay out the restored contents at a smaller size first, and its scroll anchoring
        // then moves the page when they grow. Keeping the size until the next update hides that.
        state.data = Object.freeze({ active: false, style: state.data.style });
        this.#scheduleCloakingStatesUpdate();
      } else {
        state.data = data;
      }
    }
  }

  /**
   * Updates the cloak offset based on the current viewport height
   * The cloak offset determines how far beyond the viewport posts remain uncloaked
   *
   * @private
   * @returns {boolean} Whether the offset was changed
   */
  #updateCloakOffset() {
    const newOffset = Math.ceil(this.#viewportHeight * SLACK_FACTOR);

    if (newOffset === this.#cloakOffset) {
      return false;
    }

    this.#cloakOffset = newOffset;
    return true;
  }

  /**
   * Updates the current post element reference and notifies the parent component
   * if the post model has changed
   *
   * @private
   * @param {HTMLElement} newElement - The new post element to set as current
   * @returns {void}
   */
  #updateCurrentPost(newElement) {
    if (this.#currentPostElement === newElement) {
      return;
    }

    const currentPost =
      this.#currentPostElement && elementsToPost.get(this.#currentPostElement);
    const newPost = newElement && elementsToPost.get(newElement);

    this.#currentPostElement = newElement;

    if (currentPost !== newPost) {
      this.#currentPostWasChanged({ post: newPost });
    }
  }

  /**
   * Updates the screen tracking service with the list of posts currently on screen
   * Separates posts into all visible posts and read posts
   * @private
   * @returns {void}
   */
  #updateScreenTracking() {
    const onScreenPostsNumbers = [];
    const readPostNumbers = [];

    Object.values(this.#postsOnScreen).forEach(({ post }) => {
      onScreenPostsNumbers.push(post.post_number);

      if (post.read) {
        readPostNumbers.push(post.post_number);
      }
    });

    this.#screenTrackService.setOnscreen(onScreenPostsNumbers, readPostNumbers);
  }

  /**
   * Handles window resize events by updating the cloak offset
   * and resetting the viewport observers if needed
   * @private
   * @returns {void}
   */
  #windowResizeTriggered() {
    if (this.#updateCloakOffset()) {
      this.#resetViewportObservers();
    }
  }

  /**
   * Updates the position of the eyeline debug element
   * Only used when DEBUG_EYELINE is true
   *
   * @private
   * @param {number} viewportOffset - The vertical position for the eyeline
   * @returns {void}
   */
  #updateEyelineDebugElementPosition(viewportOffset) {
    if (this.#eyelineDebugElement) {
      Object.assign(this.#eyelineDebugElement.style, {
        position: "fixed",
        top: `${viewportOffset}px`,
        width: "100%",
        border: "1px solid red",
        opacity: 1,
        zIndex: 999999,
      });
    }
  }
}
