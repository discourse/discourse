import { cached, tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { guidFor } from "@ember/object/internals";
import { processBehavior } from "discourse/float-kit/lib/behavior-handler";
import type SheetRegistry from "discourse/float-kit/services/sheet-registry";
import type SheetStackRegistry from "discourse/float-kit/services/sheet-stack-registry";
import { manuallyTrack } from "discourse/lib/tracked-tools";
import { createTweenFunction } from "./animation.ts";
import AnimationTravel from "./animation-travel.ts";
import { placementToAttribute } from "./config-normalizer.ts";
import DetentManager from "./detent-manager.ts";
import type { Dimensions } from "./dimensions-calculator.ts";
import DOMAttributes from "./dom-attributes.ts";
import FocusManagement from "./focus-management.ts";
import ObserverManager from "./observer-manager.ts";
import { registerOutletAnimation } from "./outlet-animation-config.ts";
import type Root from "./root.gts";
import ScrollProgressCalculator from "./scroll-progress-calculator.ts";
import SheetConfiguration, {
  EVENT_HANDLER_DEFAULTS,
  type Handler,
  OPTION_DEFAULTS,
  type Options,
  updateEventHandlers,
} from "./sheet-configuration.ts";
import SheetLayout from "./sheet-layout.ts";
import SheetSession from "./sheet-session.ts";
import StackingAdapter from "./stacking-adapter.ts";
import {
  BROWSER_SUPPORTS_REQUIRED_FEATURES,
  edgeAlignedNoOvershoot,
  resolveSwipeMode,
  resolveSwipeTrap,
} from "./swipe-behavior.ts";
import TimeoutManager from "./timeout-manager.ts";
import type {
  AnimationFrame,
  AnimationRegistration,
  AnimationSettings,
  SnapOutAcceleration,
} from "./types.ts";

type Segment = [number, number];

/** Shared state and DOM registrations across presentations of a sheet. */
export default class Controller {
  static EVENT_HANDLER_DEFAULTS = EVENT_HANDLER_DEFAULTS;
  static OPTION_DEFAULTS = OPTION_DEFAULTS;

  static get browserSupportsRequiredFeatures() {
    return BROWSER_SUPPORTS_REQUIRED_FEATURES;
  }

  @tracked titleElement: HTMLElement | null = null;
  @tracked descriptionElement: HTMLElement | null = null;
  @tracked bleedingBackgroundPresent = false;

  /** Ends at visual dismissal, before the retained view unmounts. */
  @tracked session: SheetSession | null = null;
  @tracked shouldRenderView = false;
  @tracked stackId: string | null = null;
  @tracked safeToUnmount = true;
  @tracked detentsConfig: Options["detents"] | null = null;
  @tracked backdropSwipeable = true;
  @tracked configurationVersion = 0;

  view: HTMLElement | null = null;
  content: HTMLElement | null = null;
  contentWrapper: HTMLElement | null = null;
  scrollContainer: HTMLElement | null = null;
  backdrop: HTMLElement | null = null;
  rootElement: HTMLElement | null = null;
  detentMarkers: (HTMLElement | null)[] = [];
  id = guidFor(this);

  dimensions: Dimensions | null = null;
  targetDetent = 1;
  currentSegment: Segment = [0, 0];
  travelStatus = "idleOutside";
  travelRange = { start: 0, end: 0 };

  lastProcessedProgress: number | null = null;
  snapOutAcceleration: SnapOutAcceleration =
    OPTION_DEFAULTS.snapOutAcceleration;
  snapToEndDetentsAcceleration: Required<Options>["snapToEndDetentsAcceleration"] =
    OPTION_DEFAULTS.snapToEndDetentsAcceleration;
  enteringAnimationSettings: AnimationSettings = null;
  exitingAnimationSettings: AnimationSettings = null;
  steppingAnimationSettings: AnimationSettings = null;
  onClickOutside: Handler<"onClickOutside"> = {
    ...Controller.EVENT_HANDLER_DEFAULTS.onClickOutside,
  };
  onEscapeKeyDown: Handler<"onEscapeKeyDown"> = {
    ...Controller.EVENT_HANDLER_DEFAULTS.onEscapeKeyDown,
  };
  onPresentAutoFocus: Handler<"onPresentAutoFocus"> = {
    ...Controller.EVENT_HANDLER_DEFAULTS.onPresentAutoFocus,
  };
  onDismissAutoFocus: Handler<"onDismissAutoFocus"> = {
    ...Controller.EVENT_HANDLER_DEFAULTS.onDismissAutoFocus,
  };
  travelProgress = 0;
  sheetStackRegistry: SheetStackRegistry | null = null;
  sheetRegistry: SheetRegistry | null = null;
  readonly travelAnimations = new Set<AnimationRegistration>();
  readonly stackingAnimations = new Set<AnimationRegistration>();
  onTravelStatusChange: Handler<"onTravelStatusChange"> | null = null;
  onTravelRangeChange: Handler<"onTravelRangeChange"> | null = null;
  onTravel: Handler<"onTravel"> | null = null;
  onTravelStart: Handler<"onTravelStart"> | null = null;
  onTravelEnd: Handler<"onTravelEnd"> | null = null;
  onActiveDetentChange: Handler<"onActiveDetentChange"> | null = null;
  onSafeToUnmountChange: Handler<"onSafeToUnmountChange"> | null = null;
  onFocusInside: Handler<"onFocusInside"> | null = null;

  readonly focusManagement = new FocusManagement(this);
  readonly timeoutManager = new TimeoutManager();
  readonly detentManager = new DetentManager(this);
  readonly domAttributes = new DOMAttributes(this);
  readonly observerManager = new ObserverManager(this);
  readonly scrollProgressCalculator = new ScrollProgressCalculator(this);
  readonly stackingAdapter = new StackingAdapter(this);
  readonly animationTravel = new AnimationTravel(this);

  rootComponent: Root | null = null;
  isDestroying = false;
  isDestroyed = false;
  markProgrammaticScroll = () => {
    this.gestures?.markProgrammaticScroll();
  };

  readonly #configuration = new SheetConfiguration();
  readonly #layout = new SheetLayout(this);

  get contentPlacement() {
    return this.#renderOptions.contentPlacement;
  }

  set contentPlacement(value) {
    this.#configuration.contentPlacement = value;
  }

  get role() {
    return this.#renderOptions.role;
  }

  set role(value) {
    this.#configuration.role = value;
  }

  get tracks() {
    const animationTrack =
      this.isOpening && this.session?.skipOpening
        ? undefined
        : this.#animationTrack;
    return this.#renderOptions.effectiveTrack(animationTrack);
  }

  set tracks(value) {
    this.#configuration.tracks = value;
  }

  get swipe() {
    return this.#renderOptions.swipe;
  }

  set swipe(value) {
    this.#configuration.swipe = value;
  }

  get swipeDismissal() {
    return this.#renderOptions.swipeDismissal;
  }

  set swipeDismissal(value) {
    this.#configuration.swipeDismissal = value;
  }

  get swipeOvershoot() {
    return this.#renderOptions.swipeOvershoot;
  }

  set swipeOvershoot(value) {
    this.#configuration.swipeOvershoot = value;
  }

  get swipeTrap() {
    return this.#renderOptions.swipeTrap;
  }

  set swipeTrap(value) {
    this.#configuration.swipeTrap = value;
  }

  get nativeFocusScrollPrevention() {
    return this.#renderOptions.nativeFocusScrollPrevention;
  }

  set nativeFocusScrollPrevention(value) {
    this.#configuration.nativeFocusScrollPrevention = value;
  }

  get inertOutside() {
    return this.#renderOptions.inertOutside;
  }

  set inertOutside(value) {
    this.#configuration.inertOutside = value;
  }

  get detents(): string[] {
    return this.detentManager.effectiveDetents;
  }

  set detents(value: Options["detents"] | null) {
    if (!this.#configuration.assignDetents(this, value)) {
      return;
    }

    this.#layout.invalidate();
    this.#layout.configurationChanged();
  }

  get #renderOptions() {
    manuallyTrack(this.configurationVersion);
    return this.#configuration;
  }

  get phase() {
    return (
      this.session?.phase ?? (this.shouldRenderView ? "retained" : "absent")
    );
  }

  get gestures() {
    return this.session?.gestures;
  }

  get activeDetent() {
    return this.session?.activeDetent ?? 0;
  }

  get isClosed() {
    return !this.session;
  }

  get isPresented() {
    return Boolean(this.session);
  }

  get isClosedPending() {
    return this.phase === "retained";
  }

  get isOpening() {
    return this.session?.isOpening ?? false;
  }

  get isOpen() {
    return this.phase === "open";
  }

  get isClosing() {
    return this.phase === "closing";
  }

  get isStepping() {
    return this.session?.isStepping ?? false;
  }

  get isFront() {
    return this.isPresented && this.stackingAdapter.isFront;
  }

  get stackingIndex() {
    return this.stackingAdapter.depth;
  }

  get belowSheetsInStack() {
    return this.stackingAdapter.below;
  }

  get staging() {
    if (this.session?.isOpening) {
      return this.session.skipOpening ? "open" : "opening";
    }
    if (this.isClosing) {
      return "closing";
    }
    if (this.isStepping) {
      return "stepping";
    }
    return this.stackingAdapter.coveredStaging;
  }

  get isScrollTrapActive() {
    return this.resolvedSwipeTrap !== "none";
  }

  get effectiveSwipeTrapClass() {
    const resolved = this.resolvedSwipeTrap;
    return resolved === "none" ? null : `swipe-trap-${resolved}`;
  }

  get resolvedSwipeTrap() {
    return resolveSwipeTrap(this);
  }

  get primaryScrollTrapAxisClass() {
    const resolved = this.resolvedSwipeTrap;
    return resolved === "none" ? "scroll-vertical" : `scroll-${resolved}`;
  }

  get scrollContainerShouldBePassThrough() {
    return !this.inertOutside && !this.backdropSwipeable;
  }

  get titleId() {
    return `${this.id}-title`;
  }

  get descriptionId() {
    return `${this.id}-description`;
  }

  get labelledById() {
    return this.titleElement?.isConnected ? this.titleId : null;
  }

  get describedById() {
    return this.descriptionElement?.isConnected ? this.descriptionId : null;
  }

  @cached
  get _swipeMode() {
    return resolveSwipeMode(this, Controller.browserSupportsRequiredFeatures);
  }

  get swipeDisabled() {
    return this._swipeMode === "disabled";
  }

  get canAcceptDismissRequest() {
    return this.isOpen;
  }

  get swipeOutDisabledWithDetent() {
    return this._swipeMode === "detents";
  }

  get edgeAlignedNoOvershoot() {
    return edgeAlignedNoOvershoot(this);
  }

  get webkitSmallSpacerMode() {
    return this._swipeMode === "small-spacer";
  }

  get isHorizontalTrack() {
    const { tracks } = this;
    return tracks === "left" || tracks === "right" || tracks === "horizontal";
  }

  get isVerticalTrack() {
    return !this.isHorizontalTrack;
  }

  get isCenteredTrack() {
    return this.tracks === "horizontal" || this.tracks === "vertical";
  }

  get contentPlacementAttribute() {
    return placementToAttribute(this.contentPlacement);
  }

  get stagingAttribute() {
    return this.staging === "none" ? "staging-none" : null;
  }

  get elementsReady() {
    const { view, content, contentWrapper, scrollContainer, dimensions } = this;
    return Boolean(
      view && content && contentWrapper && scrollContainer && dimensions
    );
  }

  get shouldFlushView() {
    return this.isPresented && !this.shouldRenderView;
  }

  get isStackAnimating() {
    return this.stackingAdapter.isAnimating;
  }

  get #animationTrack() {
    if (this.isOpening) {
      return this.animationTravel.trackFor("entering");
    }
    if (this.isClosing) {
      return this.animationTravel.trackFor("exiting");
    }
  }

  configure(options: Options = {}) {
    const previousTrack = this.#animationTrack;
    const changes = this.#configuration.update(this, options);
    const dimensionsChanged =
      changes.dimensionsChanged || previousTrack !== this.#animationTrack;
    const configurationChanged = dimensionsChanged || changes.viewChanged;

    if (changes.inertOutsideChanged && this.isPresented) {
      this.applyInertOutside();
    }

    if (configurationChanged) {
      this.gestures?.resetWebkitSmallSpacerTransform();
    }
    updateEventHandlers(this, options);

    if (dimensionsChanged) {
      this.#layout.invalidate();
    }

    if (configurationChanged) {
      this.#layout.configurationChanged();
    }
  }

  aggregatedTravelCallback(progress: number, tween: AnimationFrame["tween"]) {
    for (const animation of this.travelAnimations) {
      animation.callback(progress, tween);
    }
  }

  aggregatedStackingCallback(progress: number, tween: AnimationFrame["tween"]) {
    for (const animation of this.stackingAnimations) {
      animation.callback(progress, tween);
    }
  }

  updateTravelStatus(status: string) {
    if (this.travelStatus === status) {
      return;
    }

    this.travelStatus = status;
    const safeToUnmount = status === "idleOutside";
    if (this.safeToUnmount !== safeToUnmount) {
      this.safeToUnmount = safeToUnmount;
      this.onSafeToUnmountChange?.(safeToUnmount);
    }

    this.onTravelStatusChange?.(status);
  }

  updateTravelRange(start: number, end: number) {
    if (this.travelRange.start !== start || this.travelRange.end !== end) {
      this.travelRange = { start, end };
      this.onTravelRangeChange?.(this.travelRange);
    }
  }

  notifyTravel(progress: number, segment?: Segment | null) {
    this.onTravel?.({
      progress,
      range: segment ? { start: segment[0], end: segment[1] } : undefined,
      progressAtDetents: this.dimensions?.exactProgressValueAtDetents,
    });
  }

  @action
  setSegment(segment: Segment) {
    const prevSegment = this.currentSegment;
    this.#scheduleSegmentNotifications(segment);

    if (prevSegment[0] === segment[0] && prevSegment[1] === segment[1]) {
      return;
    }

    this.currentSegment = segment;

    if (this.swipeOutDisabledWithDetent) {
      this.gestures?.updateStuckPosition(segment);
    }

    if (this.session && segment[0] === segment[1]) {
      this.session.activeDetent = segment[0];
    }
  }

  handleOpeningTravelStart() {
    this.onTravelStart?.();
    if (!this.isOpening) {
      return;
    }

    this.notifyTravel(0, [0, 0]);

    const tween = createTweenFunction(0);
    this.aggregatedTravelCallback(0, tween);
    this.stackingAdapter.notifyBelowSheets(0);
  }

  prepareOpeningTravel() {
    this.resetViewStyles();
    this.#layout.recalculateForCurrentTrack();
    this.#layout.setInitialScrollPosition();
    this.domAttributes.setHidden();

    // The view can change its detents between presentations. Zero is reserved for dismissal.
    return Math.max(
      1,
      Math.min(this.targetDetent, this.detentManager.maxDetent)
    );
  }

  finishOpening() {
    if (!this.session?.isOpening) {
      return;
    }
    this.session.finishOpening();
    if (this.scrollContainer && this.dimensions && this.content) {
      this.domAttributes.enableScrollSnap();
    }
    this.#scheduleSegmentNotifications([this.activeDetent, this.activeDetent]);
    this.updateTravelStatus("idleInside");
    this.applyInertOutside();
    this.executeAutoFocusOnPresent();
    this.notifySettled();
  }

  notifySettled() {
    this.#layout.scheduleTrackCheck();
    this.rootComponent?.handleSheetSettled?.();
    this.stackingAdapter.settle();
  }

  beginDismissal() {
    this.focusManagement.captureFocusWasInsideOnClose();
    this.onActiveDetentChange?.(0);
    if (!this.isClosing) {
      return;
    }

    if (this.rootComponent?.effectivePresented) {
      this.rootComponent.dismiss();
    }
    this.updateTravelStatus("exiting");
  }

  prepareClosingTravel() {
    this.#layout.recalculateForCurrentTrack();
    this.domAttributes.disableScrollSnap();
  }

  finishClosing() {
    if (this.session?.phase !== "closing") {
      return;
    }
    this.session.dispose();
    this.session = null;
    this.rootComponent?.deactivateSheetLayer(true);
    this.removeAllOutletPersistedStyles();
    this.stackingAdapter.finishClosing();
    this.timeoutManager.scheduleNative(
      "pendingFlush",
      () => this.unmount(),
      3000
    );
    this.rootComponent?.handleSheetDismissed?.();
  }

  unmount() {
    if (!this.isClosedPending && !this.shouldFlushView) {
      return;
    }
    this.timeoutManager.clear("pendingFlush");
    this.session?.dispose();
    this.session = null;
    this.shouldRenderView = false;
    this.currentSegment = [0, 0];
    this.dimensions = null;
    this.lastProcessedProgress = null;
    this.updateTravelStatus("idleOutside");
    this.updateTravelRange(0, 0);
    this.rootComponent?.handleSheetClosed?.();
  }

  calculateDimensionsIfReady() {
    this.#layout.measureIfReady();
  }

  setupIntersectionObserver() {
    this.observerManager.setupIntersectionObserver();
  }

  restoreRestingDetentAfterLayout() {
    const [start, end] = this.currentSegment;

    if (
      !this.isOpen ||
      this.isStepping ||
      !this.scrollContainer ||
      !this.contentWrapper ||
      !this.dimensions ||
      start !== end
    ) {
      return;
    }

    this.animationTravel.recalculateAndTravel(end);
  }

  cleanupIntersectionObserver() {
    this.observerManager.cleanupIntersectionObserver();
  }

  @action
  registerView(view: HTMLElement) {
    this.view = view;
    this.resetViewStyles();
    if (this.isOpening) {
      this.domAttributes.setHidden();
    }
    this.calculateDimensionsIfReady();
    this.#layout.observe();
    this.sheetRegistry?.viewRegistered(this, view);
    this.session?.elementsRegistered();
  }

  @action
  unregisterView(view: HTMLElement) {
    if (this.view !== view) {
      return;
    }

    this.cleanupIntersectionObserver();
    this.observerManager.unobserveResizeTarget(view);
    this.view = null;
    this.dimensions = null;
  }

  @action
  registerRootElement(rootElement: HTMLElement) {
    this.rootElement = rootElement;
  }

  @action
  unregisterRootElement(rootElement: HTMLElement) {
    if (this.rootElement === rootElement) {
      this.rootElement = null;
    }
  }

  recalculateDimensionsFromResize(options?: {
    correctScrollPosition?: boolean;
  }) {
    this.#layout.resize(options);
  }

  cleanup() {
    if (this.isDestroying || this.isDestroyed) {
      return;
    }

    this.isDestroying = true;
    this.session?.dispose();
    this.session = null;
    this.shouldRenderView = false;
    this.animationTravel.cancelActiveTravel();
    this.timeoutManager.cleanup();
    this.removeAllOutletPersistedStyles();

    this.observerManager.cleanup();
    this.unregisterBackdrop(this.backdrop);
    this.domAttributes.cleanup();
    this.focusManagement.cleanup();
    this.stackingAdapter.release();

    this.rootComponent = null;
    this.sheetRegistry = null;
    this.sheetStackRegistry = null;
    this.view = null;
    this.rootElement = null;
    this.content = null;
    this.contentWrapper = null;
    this.scrollContainer = null;
    this.detentMarkers.length = 0;
    this.dimensions = null;
    this.isDestroyed = true;
  }

  executeAutoFocusOnPresent() {
    this.focusManagement.executeAutoFocusOnPresent();
  }

  executeAutoFocusOnDismiss() {
    this.focusManagement.executeAutoFocusOnDismiss();
  }

  setPreviouslyFocusedElement(element: Element | null) {
    this.focusManagement.setPreviouslyFocusedElement(element);
  }

  applyInertOutside() {
    this.sheetRegistry?.updateInertOutside(this, this.inertOutside);
  }

  @action
  setBleedingBackgroundPresent(value: boolean) {
    this.bleedingBackgroundPresent = value;
  }

  @action
  registerContent(content: HTMLElement) {
    this.content = content;
    this.calculateDimensionsIfReady();
    this.#layout.observe();
  }

  @action
  unregisterContent(content: HTMLElement) {
    if (this.content !== content) {
      return;
    }

    this.cleanupIntersectionObserver();
    this.observerManager.unobserveResizeTarget(content);
    this.content = null;
    this.dimensions = null;
  }

  @action
  registerTitle(element: HTMLElement) {
    this.titleElement = element;
  }

  @action
  unregisterTitle(element: HTMLElement) {
    if (this.titleElement === element) {
      this.titleElement = null;
    }
  }

  @action
  registerDescription(element: HTMLElement) {
    this.descriptionElement = element;
  }

  @action
  unregisterDescription(element: HTMLElement) {
    if (this.descriptionElement === element) {
      this.descriptionElement = null;
    }
  }

  @action
  registerContentWrapper(contentWrapper: HTMLElement) {
    this.contentWrapper = contentWrapper;
    this.session?.elementsRegistered();
  }

  @action
  unregisterContentWrapper(contentWrapper: HTMLElement) {
    if (this.contentWrapper === contentWrapper) {
      this.gestures?.resetWebkitSmallSpacerTransform();
      this.contentWrapper = null;
    }
  }

  @action
  registerScrollContainer(scrollContainer: HTMLElement) {
    this.scrollContainer = scrollContainer;

    this.calculateDimensionsIfReady();
    this.session?.elementsRegistered();
  }

  @action
  unregisterScrollContainer(scrollContainer: HTMLElement) {
    if (this.scrollContainer !== scrollContainer) {
      return;
    }

    this.timeoutManager.clear("scrollEnd");
    this.scrollContainer = null;
    this.dimensions = null;
  }

  @action
  handleScrollStateChange() {
    this.gestures?.handleScrollStateChange();
  }

  @action
  processScrollFrame() {
    this.gestures?.processScrollFrame();
  }

  @action
  handleTouchStart() {
    this.gestures?.handleTouchStart();
  }

  @action
  handleTouchEnd() {
    this.gestures?.handleTouchEnd();
  }

  @action
  handleFocus(event: FocusEvent) {
    processBehavior({
      nativeEvent: event,
      defaultBehavior: {},
      handler: this.onFocusInside,
    });
  }

  handleSwipeOut() {
    this.session?.close(true);
  }

  @action
  registerDetentMarker(detentMarker: HTMLElement, index: number) {
    this.detentMarkers.splice(this.detents.length);
    this.detentMarkers[index] = detentMarker;
    this.calculateDimensionsIfReady();
  }

  @action
  unregisterDetentMarker(detentMarker: HTMLElement, index: number) {
    if (this.detentMarkers[index] !== detentMarker) {
      return;
    }

    this.detentMarkers[index] = null;
    this.#layout.invalidate();
  }

  @action
  registerBackdrop(backdrop: HTMLElement, swipeable = true) {
    this.backdrop = backdrop;
    this.backdropSwipeable = swipeable;
    backdrop.style.opacity = "0";
    backdrop.style.willChange = "opacity";
  }

  @action
  unregisterBackdrop(backdrop = this.backdrop) {
    if (backdrop && this.backdrop && backdrop !== this.backdrop) {
      return;
    }

    this.backdrop = null;
    this.backdropSwipeable = false;
  }

  @action
  registerStackingAnimation(animation: AnimationRegistration) {
    return registerOutletAnimation(this.stackingAnimations, animation);
  }

  @action
  registerTravelAnimation(animation: AnimationRegistration) {
    return registerOutletAnimation(this.travelAnimations, animation);
  }

  removeAllOutletPersistedStyles() {
    for (const animations of [this.travelAnimations, this.stackingAnimations]) {
      for (const animation of animations) {
        animation.restorePersistedStyles?.();
      }
    }
  }

  @action
  open() {
    if (!this.isClosed || this.isDestroying) {
      return;
    }

    const remount = this.shouldRenderView;
    this.timeoutManager.clear("pendingFlush");
    this.session = new SheetSession(this);
    this.stackingAdapter.startOpening();
    if (remount) {
      this.shouldRenderView = false;
    } else {
      this.mount();
    }
  }

  mount() {
    this.shouldRenderView = true;
    this.currentSegment = [0, 0];
    this.lastProcessedProgress = null;
    this.#layout.resetProgress();
    this.travelProgress = 0;
    this.updateTravelRange(0, 0);
    if (!this.session) {
      return;
    }
    this.focusManagement.capturePreviouslyFocusedElement();
    this.session.mount();
  }

  @action
  requestPresent() {
    if (this.rootComponent) {
      this.rootComponent.present();
    } else {
      this.open();
    }
  }

  ensurePresented() {
    if (this.rootComponent?.effectivePresented === false) {
      this.rootComponent.present();
    }
  }

  @action
  close() {
    if (this.session?.phase !== "open") {
      return;
    }
    const [start, end] = this.currentSegment;
    if (
      !this.isFront ||
      (start === 0 && end === 0) ||
      (this.swipeOutDisabledWithDetent && start !== end)
    ) {
      this.ensurePresented();
      return;
    }
    this.session.close();
  }

  @action
  requestDismiss() {
    if (this.rootComponent) {
      this.rootComponent.dismiss();
    } else {
      this.close();
    }
  }

  @action
  step() {
    this.session?.step("up");
  }

  @action
  stepDown() {
    this.session?.step("down");
  }

  @action
  stepToDetent(detent: number) {
    if (this.detentManager.isValidDetent(detent)) {
      this.session?.step(detent);
    }
  }

  resetViewStyles() {
    this.domAttributes.resetViewStyles();
  }

  #scheduleSegmentNotifications(segment: Segment) {
    const session = this.session;
    queueMicrotask(() => {
      if (this.isDestroying || this.isDestroyed || session !== this.session) {
        return;
      }

      const [start, end] = segment;
      if (this.travelRange.start === start && this.travelRange.end === end) {
        return;
      }

      this.updateTravelRange(start, end);

      if (start !== end || this.isDestroying || session !== this.session) {
        return;
      }

      if (!session || session.programmaticDetent === null) {
        this.onActiveDetentChange?.(end);
      } else if (start === session.programmaticDetent) {
        session.programmaticDetent = null;
      }
    });
  }
}
