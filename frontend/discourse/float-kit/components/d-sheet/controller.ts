import { cached, tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { guidFor } from "@ember/object/internals";
import { next, schedule } from "@ember/runloop";
import { processBehavior } from "discourse/float-kit/lib/behavior-handler";
import type SheetRegistry from "discourse/float-kit/services/sheet-registry";
import type SheetStackRegistry from "discourse/float-kit/services/sheet-stack-registry";
import { manuallyTrack } from "discourse/lib/tracked-tools";
import { capabilities } from "discourse/services/capabilities";
import { createTweenFunction } from "./animation.js";
import AnimationTravel from "./animation-travel.js";
import {
  placementToAttribute,
  resolveTracksAndPlacement,
} from "./config-normalizer.ts";
import DetentManager from "./detent-manager.ts";
import DimensionCalculator from "./dimensions-calculator.js";
import DOMAttributes from "./dom-attributes.js";
import FocusManagement from "./focus-management.js";
import ObserverManager from "./observer-manager.js";
import type Root from "./root.gts";
import ScrollProgressCalculator from "./scroll-progress-calculator.ts";
import SheetSession from "./sheet-session.ts";
import StackingAdapter from "./stacking-adapter.js";
import TimeoutManager from "./timeout-manager.js";
import { resolveTravelTrack } from "./travel.js";
import type { AnimationFrame, Placement, Track } from "./types.ts";
import type View from "./view.gts";

// TODO(typescript-pending): DimensionCalculator adds the accelerator after measuring.
type Dimensions = ReturnType<DimensionCalculator["calculateDimensions"]> & {
  snapOutAccelerator?: { travelAxis: { unitless: number } };
};
type Segment = [number, number];
type Registration = Parameters<
  SheetStackRegistry["registerStackingAnimation"]
>[1];
type Options = Omit<
  View["args"],
  "sheet" | "shouldRenderView" | "bottomColorHint"
> &
  Pick<
    Root["args"],
    | "role"
    | "activeDetent"
    | "defaultActiveDetent"
    | "onActiveDetentChange"
    | "onSafeToUnmountChange"
  > & {
    sheetRegistry?: SheetRegistry | null;
    sheetStackRegistry?: SheetStackRegistry | null;
  };
type OptionKey = keyof typeof Controller.OPTION_DEFAULTS;
type HandlerKey = keyof typeof Controller.EVENT_HANDLER_DEFAULTS;

const BROWSER_SUPPORTS_REQUIRED_FEATURES = (() => {
  const supportsScrollSnap =
    typeof CSS !== "undefined" && CSS.supports("scroll-snap-align: start");

  const supportsIntersectionObserver =
    typeof window !== "undefined" &&
    "IntersectionObserver" in window &&
    "IntersectionObserverEntry" in window &&
    "intersectionRatio" in window.IntersectionObserverEntry.prototype;

  return supportsScrollSnap && supportsIntersectionObserver;
})();

const DIMENSION_AFFECTING_OPTIONS = new Set([
  "contentPlacement",
  "role",
  "snapOutAcceleration",
  "snapToEndDetentsAcceleration",
  "swipe",
  "swipeDismissal",
  "swipeOvershoot",
  "tracks",
]);

const RENDER_AFFECTING_OPTIONS = new Set([
  ...DIMENSION_AFFECTING_OPTIONS,
  "swipeTrap",
  "nativeFocusScrollPrevention",
  "inertOutside",
]);

const OPPOSITE_TRACK_AXES: Readonly<Partial<Record<string, Track>>> =
  Object.freeze({
    "bottom:top": "vertical",
    "left:right": "horizontal",
    "right:left": "horizontal",
    "top:bottom": "vertical",
  });

const STAGING_STATE_BY_ANIMATION_OPTION: Readonly<
  Partial<Record<OptionKey, "isOpening" | "isClosing">>
> = Object.freeze({
  enteringAnimationSettings: "isOpening",
  exitingAnimationSettings: "isClosing",
});

/** Shared state and DOM registrations across presentations of a sheet. */
export default class Controller {
  static EVENT_HANDLER_DEFAULTS = {
    onClickOutside: {
      dismiss: true,
      stopOverlayPropagation: true,
    },
    onEscapeKeyDown: {
      nativePreventDefault: true,
      dismiss: true,
      stopOverlayPropagation: true,
    },
    onPresentAutoFocus: { focus: true },
    onDismissAutoFocus: { focus: true },
  };

  static OPTION_DEFAULTS = {
    contentPlacement: "bottom",
    role: undefined,
    swipe: true,
    swipeDismissal: true,
    swipeOvershoot: true,
    swipeTrap: undefined,
    onFocusInside: null,
    nativeFocusScrollPrevention: true,
    inertOutside: true,
    enteringAnimationSettings: null,
    exitingAnimationSettings: null,
    steppingAnimationSettings: null,
    snapOutAcceleration: "auto",
    snapToEndDetentsAcceleration: "auto",
    onTravelStatusChange: null,
    onTravelRangeChange: null,
    onTravel: null,
    onTravelStart: null,
    onTravelEnd: null,
    sheetStackRegistry: null,
    sheetRegistry: null,
    tracks: "bottom",
  } as const;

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
  enteringAnimationSettings: Required<Options>["enteringAnimationSettings"] =
    null;
  exitingAnimationSettings: Required<Options>["exitingAnimationSettings"] =
    null;
  steppingAnimationSettings: Required<Options>["steppingAnimationSettings"] =
    null;
  snapOutAcceleration: Required<Options>["snapOutAcceleration"] = "auto";
  snapToEndDetentsAcceleration: Required<Options>["snapToEndDetentsAcceleration"] =
    "auto";
  onClickOutside: NonNullable<Options["onClickOutside"]> = {
    ...Controller.EVENT_HANDLER_DEFAULTS.onClickOutside,
  };
  onEscapeKeyDown: NonNullable<Options["onEscapeKeyDown"]> = {
    ...Controller.EVENT_HANDLER_DEFAULTS.onEscapeKeyDown,
  };
  onPresentAutoFocus: NonNullable<Options["onPresentAutoFocus"]> = {
    ...Controller.EVENT_HANDLER_DEFAULTS.onPresentAutoFocus,
  };
  onDismissAutoFocus: NonNullable<Options["onDismissAutoFocus"]> = {
    ...Controller.EVENT_HANDLER_DEFAULTS.onDismissAutoFocus,
  };
  travelProgress = 0;
  sheetStackRegistry: SheetStackRegistry | null = null;
  sheetRegistry: SheetRegistry | null = null;
  travelAnimations: Registration[] = [];
  stackingAnimations: Registration[] = [];
  onTravelStatusChange: NonNullable<Options["onTravelStatusChange"]> | null =
    null;
  onTravelRangeChange: NonNullable<Options["onTravelRangeChange"]> | null =
    null;
  onTravel: NonNullable<Options["onTravel"]> | null = null;

  onTravelStart: NonNullable<Options["onTravelStart"]> | null = null;

  onTravelEnd: NonNullable<Options["onTravelEnd"]> | null = null;

  onActiveDetentChange: NonNullable<Options["onActiveDetentChange"]> | null =
    null;
  onSafeToUnmountChange: NonNullable<Options["onSafeToUnmountChange"]> | null =
    null;
  onFocusInside: NonNullable<Options["onFocusInside"]> | null = null;
  focusManagement: FocusManagement | null = null;
  timeoutManager;
  detentManager;
  domAttributes;
  observerManager;
  scrollProgressCalculator;
  stackingAdapter;
  animationTravel;
  rootComponent: Root | null = null;
  isDestroying = false;
  isDestroyed = false;
  markProgrammaticScroll = () => {
    this.gestures?.markProgrammaticScroll();
  };
  #activeDetentConfigurationInitialized = false;
  #configurationVersionBumpScheduled = false;
  #controlledActiveDetent: number | undefined;
  #defaultActiveDetent: number | undefined;
  #dimensionRecalculationPending = false;
  #dimensionRecalculationScheduled = false;
  #dimensionsTrack: Track | null = null;
  #initialControlledActiveDetent: number | null = null;
  #progressBeforeDimensionRecalculation: number | null = null;
  #renderConfigurationPending = false;
  #trackDimensionRecalculationScheduled = false;
  #contentPlacement: Placement = "bottom";
  #inertOutside = true;
  #nativeFocusScrollPrevention = true;
  #role: Options["role"];
  #swipe = true;
  #swipeDismissal = true;
  #swipeOvershoot = true;
  #swipeTrap: Options["swipeTrap"];
  #tracks: Track = "bottom";

  constructor() {
    this.focusManagement = new FocusManagement(this);
    this.timeoutManager = new TimeoutManager();
    this.detentManager = new DetentManager(this);
    this.domAttributes = new DOMAttributes(this);
    this.observerManager = new ObserverManager(this);
    this.scrollProgressCalculator = new ScrollProgressCalculator(this);
    this.stackingAdapter = new StackingAdapter(this);
    this.animationTravel = new AnimationTravel(this);
  }

  get contentPlacement() {
    manuallyTrack(this.configurationVersion);
    return this.#contentPlacement;
  }

  set contentPlacement(value) {
    this.#contentPlacement = value;
  }

  get role() {
    manuallyTrack(this.configurationVersion);
    return this.#role;
  }

  set role(value) {
    this.#role = value;
  }

  get tracks() {
    manuallyTrack(this.configurationVersion);

    let animationTrack;
    if (this.staging === "opening") {
      animationTrack = this.enteringAnimationSettings?.track;
    } else if (this.isClosing) {
      animationTrack = this.exitingAnimationSettings?.track;
    }

    return (
      OPPOSITE_TRACK_AXES[`${this.#tracks}:${animationTrack}`] ?? this.#tracks
    );
  }

  set tracks(value) {
    this.#tracks = value;
  }

  get swipe() {
    manuallyTrack(this.configurationVersion);
    return this.#swipe;
  }

  set swipe(value) {
    this.#swipe = value;
  }

  get swipeDismissal() {
    manuallyTrack(this.configurationVersion);
    return this.#swipeDismissal;
  }

  set swipeDismissal(value) {
    this.#swipeDismissal = value;
  }

  get swipeOvershoot() {
    manuallyTrack(this.configurationVersion);
    return this.#swipeOvershoot;
  }

  set swipeOvershoot(value) {
    this.#swipeOvershoot = value;
  }

  get swipeTrap() {
    manuallyTrack(this.configurationVersion);
    return this.#swipeTrap;
  }

  set swipeTrap(value) {
    this.#swipeTrap = value;
  }

  get nativeFocusScrollPrevention() {
    manuallyTrack(this.configurationVersion);
    return this.#nativeFocusScrollPrevention;
  }

  set nativeFocusScrollPrevention(value) {
    this.#nativeFocusScrollPrevention = value;
  }

  get inertOutside() {
    manuallyTrack(this.configurationVersion);
    return this.#inertOutside;
  }

  set inertOutside(value) {
    this.#inertOutside = value;
  }

  get detents(): string[] {
    return this.detentManager.effectiveDetents;
  }

  set detents(value: Options["detents"] | null) {
    if (!this.#assignDetents(value)) {
      return;
    }

    this.#invalidateDimensions();
    this.#scheduleRenderConfigurationUpdate();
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
    return this.phase === "mounting" || this.phase === "opening";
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
    if (this.isOpening) {
      return this.session!.skipOpening ? "open" : "opening";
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
    const trap = this.swipeTrap;
    const { x, y } =
      typeof trap === "boolean" ? { x: trap, y: trap } : (trap ?? {});
    const horizontal = this.isHorizontalTrack;
    const appleModalTrap =
      capabilities.isAppleMobile &&
      this.inertOutside &&
      !this.ancestorPrimarySwipeTrapActiveOnYAxis;

    const trapHorizontal = x ?? horizontal;
    const trapVertical =
      appleModalTrap ||
      (horizontal ? y : !capabilities.isAndroidChromiumBrowser && (y ?? true));

    if (trapHorizontal) {
      return trapVertical ? "both" : "horizontal";
    }

    return trapVertical ? "vertical" : "none";
  }

  get ancestorPrimarySwipeTrapActiveOnYAxis(): boolean {
    const ancestor = this.sheetRegistry?.findContainingSheet(
      this.rootElement,
      this
    );
    const resolved = ancestor?.resolvedSwipeTrap;
    return resolved === "vertical" || resolved === "both";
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
  get swipeBehaviorFlags() {
    const swipeAvailable =
      Boolean(this.swipe) && Controller.browserSupportsRequiredFeatures;
    const dismissalDisabled =
      this.role === "alertdialog" || !this.swipeDismissal;
    const preventDismissal = swipeAvailable && dismissalDisabled && this.isOpen;
    const swipeOutDisabledWithDetent =
      preventDismissal && Boolean(this.detentsConfig);
    const needsSwipeRestriction = preventDismissal && !this.detentsConfig;
    const webkitSmallSpacerMode =
      needsSwipeRestriction &&
      !this.edgeAlignedNoOvershoot &&
      capabilities.isWebKit;

    return {
      swipeDisabled: swipeAvailable
        ? needsSwipeRestriction && !webkitSmallSpacerMode
        : !this.isClosed,
      swipeOutDisabledWithDetent,
      webkitSmallSpacerMode,
    };
  }

  get swipeDisabled() {
    return this.swipeBehaviorFlags.swipeDisabled;
  }

  get canAcceptDismissRequest() {
    return this.isOpen;
  }

  get swipeOutDisabledWithDetent() {
    return this.swipeBehaviorFlags.swipeOutDisabledWithDetent;
  }

  get edgeAlignedNoOvershoot() {
    if (this.swipeOvershoot) {
      return false;
    }

    const isDismissalDisabled =
      this.role === "alertdialog" || !this.swipeDismissal;
    return !this.isCenteredTrack || isDismissalDisabled;
  }

  get webkitSmallSpacerMode() {
    return this.swipeBehaviorFlags.webkitSmallSpacerMode;
  }

  get isHorizontalTrack() {
    return (
      this.tracks === "left" ||
      this.tracks === "right" ||
      this.tracks === "horizontal"
    );
  }

  get isVerticalTrack() {
    return (
      this.tracks === "top" ||
      this.tracks === "bottom" ||
      this.tracks === "vertical"
    );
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
    return Boolean(
      this.view &&
      this.content &&
      this.contentWrapper &&
      this.scrollContainer &&
      this.dimensions
    );
  }

  get shouldFlushView() {
    return this.isPresented && !this.shouldRenderView;
  }

  get isStackAnimating() {
    return this.stackingAdapter.isAnimating;
  }

  configure(options: Options = {}) {
    let configurationChanged = false;
    let dimensionsChanged = false;
    let inertOutsideChanged = false;
    const assignConfig = <K extends OptionKey>(
      key: K,
      value: Controller[K]
    ) => {
      const currentValue = key === "tracks" ? this.#tracks : this[key];
      if (currentValue === value) {
        return;
      }

      const stagingState = STAGING_STATE_BY_ANIMATION_OPTION[key];
      const stagingTrackChanged =
        Boolean(stagingState) &&
        this[stagingState!] &&
        (currentValue as Options["enteringAnimationSettings"])?.track !==
          (value as Options["enteringAnimationSettings"])?.track;

      (this as Controller)[key] = value;
      inertOutsideChanged ||= key === "inertOutside";
      configurationChanged ||=
        RENDER_AFFECTING_OPTIONS.has(key) || stagingTrackChanged;
      dimensionsChanged ||=
        DIMENSION_AFFECTING_OPTIONS.has(key) || stagingTrackChanged;
    };

    if ("activeDetent" in options || "defaultActiveDetent" in options) {
      this.#configureActiveDetent(options);
    }

    if ("onActiveDetentChange" in options) {
      this.onActiveDetentChange = options.onActiveDetentChange ?? null;
    }

    if ("onSafeToUnmountChange" in options) {
      this.onSafeToUnmountChange = options.onSafeToUnmountChange ?? null;
    }

    if ("detents" in options && this.#assignDetents(options.detents)) {
      configurationChanged = true;
      dimensionsChanged = true;
    }

    if ("tracks" in options || "contentPlacement" in options) {
      const result = resolveTracksAndPlacement(
        options,
        Controller.OPTION_DEFAULTS
      );
      assignConfig("tracks", result.tracks);
      assignConfig("contentPlacement", result.contentPlacement);
    }

    for (const [key, defaultValue] of Object.entries(
      Controller.OPTION_DEFAULTS
    ) as [OptionKey, Controller[OptionKey]][]) {
      if (key === "tracks" || key === "contentPlacement") {
        continue;
      }

      if (key in options) {
        assignConfig(
          key,
          options[key] === undefined ? defaultValue : options[key]
        );
      }
    }

    if (inertOutsideChanged && this.isPresented) {
      this.applyInertOutside();
    }

    if (configurationChanged) {
      this.gestures?.resetWebkitSmallSpacerTransform();
    }

    for (const [key, defaults] of Object.entries(
      Controller.EVENT_HANDLER_DEFAULTS
    ) as [
      HandlerKey,
      (typeof Controller.EVENT_HANDLER_DEFAULTS)[HandlerKey],
    ][]) {
      if (!(key in options)) {
        continue;
      }

      const handler = options[key];
      this[key] =
        typeof handler === "function" ? handler : { ...defaults, ...handler };
    }

    if (dimensionsChanged) {
      this.#invalidateDimensions();
    }

    if (configurationChanged) {
      this.#scheduleRenderConfigurationUpdate();
    }
  }

  aggregatedTravelCallback(progress: number, tween: AnimationFrame["tween"]) {
    const animations = this.travelAnimations;
    for (let i = 0, len = animations.length; i < len; i++) {
      animations[i].callback(progress, tween);
    }
  }

  aggregatedStackingCallback(progress: number, tween: AnimationFrame["tween"]) {
    const animations = this.stackingAnimations;
    for (let i = 0, len = animations.length; i < len; i++) {
      animations[i].callback(progress, tween);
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
    this.notifyTravel(0, [0, 0]);

    const tween = createTweenFunction(0);
    this.aggregatedTravelCallback(0, tween);
    this.stackingAdapter.notifyBelowSheets(0);
  }

  startOpeningAnimation() {
    this.resetViewStyles();
    this.#recalculateDimensionsForCurrentTrack();
    this.setInitialScrollPosition();
    this.domAttributes.setHidden();
    this.session!.travelTo(this.targetDetent, () => this.finishOpening());
  }

  finishOpening() {
    if (!this.isOpening) {
      return;
    }
    this.session!.finishOpening();
    this.updateScrollSnapBehavior();
    this.#scheduleSegmentNotifications([this.activeDetent, this.activeDetent]);
    this.updateTravelStatus("idleInside");
    this.applyInertOutside();
    this.executeAutoFocusOnPresent();
    this.notifySettled();
  }

  notifySettled() {
    this.scheduleTrackDimensionRecalculation();
    this.rootComponent?.handleSheetSettled?.();
    this.stackingAdapter.settle();
  }

  beginDismissal() {
    this.focusManagement!.captureFocusWasInsideOnClose();
    this.onActiveDetentChange?.(0);
    this.ensureDismissed();
    this.updateTravelStatus("exiting");
  }

  startClosingAnimation() {
    this.#recalculateDimensionsForCurrentTrack();
    this.domAttributes.disableScrollSnap();
    this.session!.travelTo(0, () => this.finishClosing());
  }

  finishClosing() {
    if (!this.isClosing) {
      return;
    }
    this.session!.dispose();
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
    if (this.#renderConfigurationPending || this.isClosed) {
      return;
    }

    const expectedMarkerCount = this.detents.length;
    const registeredMarkers = this.detentMarkers.slice(0, expectedMarkerCount);
    const hasRequiredMarkers =
      registeredMarkers.length === expectedMarkerCount &&
      registeredMarkers.every((marker) => marker?.isConnected);

    if (
      !this.view ||
      !this.content ||
      !this.scrollContainer ||
      !hasRequiredMarkers
    ) {
      return;
    }

    if (this.#dimensionRecalculationPending) {
      this.#dimensionRecalculationPending = false;
      this.recalculateDimensionsFromResize();
    } else if (!this.dimensions) {
      this.dimensions = this.#calculateDimensions();
      this.setInitialScrollPosition();
    }
    this.session!.elementsRegistered();
  }

  setInitialScrollPosition() {
    if (!this.scrollContainer || !this.dimensions) {
      return;
    }

    const configuredEnteringTrack =
      this.staging === "opening"
        ? this.enteringAnimationSettings?.track
        : undefined;
    const enteringTrack = resolveTravelTrack(
      configuredEnteringTrack,
      this.tracks
    );
    const isHorizontal = enteringTrack === "left" || enteringTrack === "right";
    const isBackTrack = enteringTrack === "bottom" || enteringTrack === "right";

    if (isHorizontal) {
      this.scrollContainer.scrollLeft = isBackTrack
        ? 0
        : this.scrollContainer.scrollWidth;
    } else {
      this.scrollContainer.scrollTop = isBackTrack
        ? 0
        : this.scrollContainer.scrollHeight;
    }
  }

  setScrollPositionToDetent(detentIndex: number) {
    if (!this.scrollContainer || !this.dimensions) {
      return;
    }

    const progressAtDetent =
      this.dimensions.progressValueAtDetents?.[detentIndex]?.exact;
    if (progressAtDetent === undefined) {
      return;
    }

    const scrollDistance =
      progressAtDetent * this.dimensions.content.travelAxis.unitless;
    const isHorizontal = this.isHorizontalTrack;

    if (isHorizontal) {
      this.scrollContainer.scrollLeft = scrollDistance;
    } else {
      this.scrollContainer.scrollTop = scrollDistance;
    }

    if (this.session) {
      this.session.activeDetent = detentIndex;
    }
    this.currentSegment = [detentIndex, detentIndex];
  }

  setupIntersectionObserver() {
    this.observerManager.setupIntersectionObserver();
  }

  restoreRestingDetentAfterLayout() {
    const [segmentStart, segmentEnd] = this.currentSegment;

    if (
      !this.isOpen ||
      this.isStepping ||
      !this.scrollContainer ||
      !this.contentWrapper ||
      !this.dimensions ||
      segmentStart !== segmentEnd
    ) {
      return;
    }

    this.animationTravel.recalculateAndTravel(segmentEnd);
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
    this.setupResizeObserver();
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

  setupResizeObserver() {
    const canRecalculate = () => {
      return Boolean(
        this.isPresented &&
        this.view &&
        this.content &&
        this.scrollContainer &&
        this.dimensions
      );
    };

    this.observerManager.setupResizeObserver({
      onInitialContentResize: () => {
        if (canRecalculate()) {
          this.recalculateDimensionsFromResize({
            correctScrollPosition: false,
          });
        } else {
          this.calculateDimensionsIfReady();
        }
      },
      onResize: () => {
        if (canRecalculate()) {
          this.recalculateDimensionsFromResize();
        }
      },
    });
  }

  scheduleTrackDimensionRecalculation() {
    if (this.#trackDimensionRecalculationScheduled) {
      return;
    }

    this.#trackDimensionRecalculationScheduled = true;

    next(() => {
      schedule("afterRender", () => {
        this.#trackDimensionRecalculationScheduled = false;

        if (this.isDestroying || this.isDestroyed) {
          return;
        }

        this.#recalculateDimensionsForCurrentTrack();
      });
    });
  }

  recalculateDimensionsFromResize({ correctScrollPosition = true } = {}) {
    const previousProgress =
      this.#progressBeforeDimensionRecalculation ??
      this.#currentProgressForDimensionRecalculation(this.dimensions);
    const dimensions = this.#calculateDimensions();
    const destinationDetent = this.#closestDetentToProgress(
      previousProgress,
      dimensions
    );

    this.#progressBeforeDimensionRecalculation = null;
    this.dimensions = dimensions;
    this.setSegment([destinationDetent, destinationDetent]);

    if (destinationDetent !== null) {
      this.lastProcessedProgress =
        dimensions.exactProgressValueAtDetents[destinationDetent];
    }

    if (
      correctScrollPosition &&
      destinationDetent > 0 &&
      this.isOpen &&
      !this.isStepping
    ) {
      this.animationTravel.recalculateAndTravel(destinationDetent);
    }

    if (!this.isOpen) {
      return;
    }

    if (this.swipeDisabled || this.swipeOutDisabledWithDetent) {
      this.cleanupIntersectionObserver();
    } else {
      this.setupIntersectionObserver();
    }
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
    this.focusManagement!.cleanup();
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
    this.focusManagement!.executeAutoFocusOnPresent();
  }

  executeAutoFocusOnDismiss() {
    this.focusManagement!.executeAutoFocusOnDismiss();
  }

  setPreviouslyFocusedElement(element: EventTarget | null) {
    this.focusManagement!.setPreviouslyFocusedElement(element);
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
    this.setupResizeObserver();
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

  updateScrollSnapBehavior() {
    if (!this.scrollContainer || !this.dimensions || !this.content) {
      return;
    }

    this.domAttributes.enableScrollSnap();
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
    this.#invalidateDimensions();
  }

  @action
  registerBackdrop(backdrop: HTMLElement, swipeable = true) {
    this.backdrop = backdrop;
    this.backdropSwipeable = swipeable;
    (backdrop.style as { opacity: string | number }).opacity = 0;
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
  registerStackingAnimation(animation: Registration) {
    this.stackingAnimations.push(animation);

    return () => {
      const index = this.stackingAnimations.indexOf(animation);
      if (index !== -1) {
        this.stackingAnimations.splice(index, 1);
      }
    };
  }

  @action
  registerTravelAnimation(animation: Registration) {
    this.travelAnimations.push(animation);

    return () => {
      const index = this.travelAnimations.indexOf(animation);
      if (index !== -1) {
        this.travelAnimations.splice(index, 1);
      }
    };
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
    this.#dimensionRecalculationPending = false;
    this.#progressBeforeDimensionRecalculation = null;
    this.travelProgress = 0;
    this.updateTravelRange(0, 0);
    this.focusManagement!.capturePreviouslyFocusedElement();
    this.session!.mount();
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

  ensureDismissed() {
    if (this.rootComponent?.effectivePresented) {
      this.rootComponent.dismiss();
    }
  }

  @action
  close() {
    if (!this.isOpen) {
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
    this.session!.close();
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

  syncActiveDetent(
    activeDetent: number | undefined,
    openingDetent = activeDetent
  ) {
    const shouldStep =
      this.isOpen &&
      this.currentSegment[0] !== activeDetent &&
      this.currentSegment[1] !== activeDetent &&
      this.session!.programmaticDetent !== activeDetent &&
      this.detentManager.isValidDetent(activeDetent);

    this.targetDetent = openingDetent!;

    if (shouldStep) {
      this.stepToDetent(activeDetent);
    }
  }

  resetViewStyles() {
    this.domAttributes.resetViewStyles();
  }

  #configureActiveDetent(options: Options) {
    if (!this.#activeDetentConfigurationInitialized) {
      this.#activeDetentConfigurationInitialized = true;
      if (Number.isInteger(options.activeDetent) && options.activeDetent! > 0) {
        this.#initialControlledActiveDetent = options.activeDetent!;
      }
    }

    if ("defaultActiveDetent" in options) {
      this.#defaultActiveDetent = options.defaultActiveDetent;
    }
    if ("activeDetent" in options) {
      this.#controlledActiveDetent = options.activeDetent;
      this.syncActiveDetent(options.activeDetent, this.#resolveOpeningDetent());
    } else {
      this.targetDetent = this.#resolveOpeningDetent();
    }
  }

  #resolveOpeningDetent() {
    if (Number.isInteger(this.#defaultActiveDetent)) {
      return this.#defaultActiveDetent!;
    }
    if (
      Number.isInteger(this.#controlledActiveDetent) &&
      this.#controlledActiveDetent! > 0
    ) {
      return this.#controlledActiveDetent!;
    }
    return this.#initialControlledActiveDetent ?? 1;
  }

  #scheduleRenderConfigurationUpdate() {
    this.#renderConfigurationPending = true;
    this.#scheduleConfigurationVersionBump();
    this.#scheduleDimensionRecalculation();
  }

  #scheduleConfigurationVersionBump() {
    if (this.#configurationVersionBumpScheduled) {
      return;
    }

    this.#configurationVersionBumpScheduled = true;

    schedule("afterRender", () => {
      this.#configurationVersionBumpScheduled = false;

      if (this.isDestroying || this.isDestroyed) {
        return;
      }

      this.configurationVersion++;
    });
  }

  #invalidateDimensions() {
    const shouldRecalculate =
      this.dimensions !== null || this.#dimensionRecalculationPending;

    if (this.dimensions && !this.#dimensionRecalculationPending) {
      this.#progressBeforeDimensionRecalculation =
        this.#currentProgressForDimensionRecalculation(this.dimensions);
    }

    this.cleanupIntersectionObserver();
    this.observerManager.resetResizeObservationCycle();
    this.dimensions = null;

    if (!shouldRecalculate) {
      return;
    }

    this.#dimensionRecalculationPending = true;
    this.#scheduleDimensionRecalculation();
  }

  #scheduleDimensionRecalculation() {
    if (this.#dimensionRecalculationScheduled) {
      return;
    }

    this.#dimensionRecalculationScheduled = true;

    next(() => {
      schedule("afterRender", () => {
        this.#dimensionRecalculationScheduled = false;

        if (this.isDestroying || this.isDestroyed) {
          return;
        }

        this.#renderConfigurationPending = false;
        this.calculateDimensionsIfReady();
      });
    });
  }

  #currentProgressForDimensionRecalculation(dimensions: Dimensions | null) {
    const progressValues = dimensions?.progressValueAtDetents;

    if (!progressValues?.length) {
      return 0;
    }

    return progressValues[this.currentSegment[1]]?.exact ?? 1;
  }

  #closestDetentToProgress(progress: number, dimensions: Dimensions) {
    const progressValues = dimensions.exactProgressValueAtDetents;
    let closestIndex = 0;

    for (let index = 1; index < progressValues.length; index++) {
      if (
        Math.abs(progressValues[index] - progress) <
        Math.abs(progressValues[closestIndex] - progress)
      ) {
        closestIndex = index;
      }
    }

    return closestIndex;
  }

  #assignDetents(value: Options["detents"] | null) {
    if (this.detentsConfig === value) {
      return false;
    }

    this.detentsConfig = value;
    this.detentMarkers.splice(this.detents.length);
    return true;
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

      if (start === end) {
        if (!session || session.programmaticDetent === null) {
          this.onActiveDetentChange?.(end);
        } else if (start === session.programmaticDetent) {
          session.programmaticDetent = null;
        }
      }
    });
  }

  #getDimensionCalculatorOptions() {
    return {
      swipeOutDisabledWithDetent: this.swipeOutDisabledWithDetent,
      snapOutAcceleration: this.snapOutAcceleration,
      snapToEndDetentsAcceleration: this.snapToEndDetentsAcceleration,
      edgeAlignedNoOvershoot: this.edgeAlignedNoOvershoot,
      webkitSmallSpacerMode: this.webkitSmallSpacerMode,
    };
  }

  #calculateDimensions() {
    const tracks = this.tracks;
    const calculator = new DimensionCalculator({
      view: this.view,
      content: this.content,
      scrollContainer: this.scrollContainer,
      detentMarkers: this.detentMarkers,
    });

    const dimensions = calculator.calculateDimensions(
      tracks,
      this.contentPlacement,
      this.#getDimensionCalculatorOptions()
    );

    this.#dimensionsTrack = tracks;
    return dimensions;
  }

  #recalculateDimensionsForCurrentTrack() {
    if (
      !this.isPresented ||
      !this.view ||
      !this.content ||
      !this.scrollContainer ||
      !this.dimensions ||
      this.#dimensionsTrack === this.tracks
    ) {
      return;
    }

    this.recalculateDimensionsFromResize();
  }
}
