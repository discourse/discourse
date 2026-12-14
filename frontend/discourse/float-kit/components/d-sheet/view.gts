import Component from "@glimmer/component";
import { cached } from "@glimmer/tracking";
import { untrack } from "@glimmer/validator";
import { registerDestructor } from "@ember/destroyable";
import { concat } from "@ember/helper";
import type Owner from "@ember/owner";
import { cancel, schedule } from "@ember/runloop";
import type { WithBoundArgs } from "@glint/template";
import { modifier } from "ember-modifier";
import type { BehaviorHandler } from "discourse/float-kit/lib/behavior-handler";
import { capabilities } from "discourse/services/capabilities";
import concatClass from "discourse/ui-kit/helpers/d-concat-class";
import mergeSheetAttributes from "../../modifiers/merge-sheet-attributes.ts";
import nativeFocusScrollPrevention from "../d-scroll/native-focus-scroll-prevention.ts";
import Backdrop from "./backdrop.gts";
import Content from "./content.gts";
import type Controller from "./controller.js";
import registerSheetElement from "./register-sheet-element.ts";
import type Root from "./root.gts";
import { scrollTrapModifier } from "./scroll-trap-modifier.ts";

type Edge = "top" | "right" | "bottom" | "left";
type Range = { start: number; end: number };
type AnimationSettings =
  | string
  | {
      skip?: boolean;
      easing?: string;
      duration?: number;
      contentMove?: boolean;
      track?: Edge;
      preset?: string;
      stiffness?: number;
      damping?: number;
      mass?: number;
    }
  | null;

interface ViewArgs {
  /** Controller yielded by the sheet root. */
  sheet: Controller;
  /** Override the controller's mount and retention policy. */
  shouldRenderView?: boolean;
  /** Show the color fade at the bottom of WebKit views. */
  bottomColorHint?: boolean;
  /** Position of the sheet at rest. */
  contentPlacement?: Edge | "center";
  /** Direction or pair of directions in which the sheet travels. */
  tracks?: Edge | "vertical" | "horizontal" | readonly Edge[];
  /** Intermediate stops before the full content height or width. */
  detents?: string | readonly string[];
  /** Animation for presentation. */
  enteringAnimationSettings?: AnimationSettings;
  /** Animation for dismissal. */
  exitingAnimationSettings?: AnimationSettings;
  /** Animation between detents. */
  steppingAnimationSettings?: AnimationSettings;
  /** Override the root's restriction on interaction outside the sheet. */
  inertOutside?: boolean;
  /** Prevent native focus scrolling from moving the sheet. */
  nativeFocusScrollPrevention?: boolean;
  /** Handle a click outside this sheet. */
  onClickOutside?: BehaviorHandler<
    "dismiss" | "stopOverlayPropagation",
    MouseEvent
  >;
  /** Control focus restoration on dismissal. */
  onDismissAutoFocus?: BehaviorHandler<"focus", null>;
  /** Handle Escape before it reaches lower layers. */
  onEscapeKeyDown?: BehaviorHandler<
    "dismiss" | "stopOverlayPropagation" | "nativePreventDefault",
    KeyboardEvent
  >;
  /** Observe focus inside the sheet. */
  onFocusInside?: BehaviorHandler<never, FocusEvent>;
  /** Control initial focus on presentation. */
  onPresentAutoFocus?: BehaviorHandler<"focus", null>;
  /** Receive progress and the current detent interval. */
  onTravel?: (event: {
    progress: number;
    range?: Range;
    progressAtDetents?: number[];
  }) => void;
  /** Called after travel finishes. */
  onTravelEnd?: () => void;
  /** Called when the current detent interval changes. */
  onTravelRangeChange?: (range: Range) => void;
  /** Called when travel begins. */
  onTravelStart?: () => void;
  /** Receive changes to the sheet's travel status. */
  onTravelStatusChange?: (status: string) => void;
  /** Accelerate a swipe toward dismissal. */
  snapOutAcceleration?: "auto" | boolean;
  /** Accelerate settling at an end detent. */
  snapToEndDetentsAcceleration?: "auto" | boolean;
  /** Allow swipe gestures. */
  swipe?: boolean;
  /** Allow dismissal by swiping. */
  swipeDismissal?: boolean;
  /** Allow overshoot at the edge of travel. */
  swipeOvershoot?: boolean;
  /** Contain swipe gestures on one or both axes. */
  swipeTrap?: boolean | { x?: boolean; y?: boolean };
}

export default class View extends Component<{
  Element: HTMLDivElement;
  Args: ViewArgs;
  Blocks: {
    default: [
      {
        Backdrop: WithBoundArgs<typeof Backdrop, "sheet">;
        Content: WithBoundArgs<typeof Content, "sheet">;
      },
    ];
  };
}> {
  configureSheet = modifier(
    (
      _element: HTMLDivElement,
      [sheet, configuration]: [Controller, View["configuration"]]
    ) => {
      this.configureSheetController(sheet, configuration);
    }
  );
  #lastSheet?: Controller;
  #lastConfiguration?: View["configuration"];

  constructor(owner: Owner, args: ViewArgs) {
    super(owner, args);

    this.configureSheetController(this.args.sheet);

    const root = this.root;
    if (!root) {
      return;
    }

    let registration: ReturnType<typeof schedule> | null = schedule(
      "afterRender",
      () => {
        if (this.isDestroying || root.isDestroying) {
          return;
        }

        registration = null;
        root.registerViewConfigurationProvider(this);
      }
    );

    registerDestructor(this, () => {
      if (registration) {
        cancel(registration);
      } else {
        root.unregisterViewConfigurationProvider(this);
      }
    });
  }

  get root() {
    // TODO(typescript-pending): Controller currently infers rootComponent as null.
    return this.args.sheet?.rootComponent as Root | null | undefined;
  }

  @cached
  get configuration() {
    return {
      contentPlacement: this.args.contentPlacement,
      detents: this.args.detents,
      enteringAnimationSettings: this.args.enteringAnimationSettings,
      exitingAnimationSettings: this.args.exitingAnimationSettings,
      inertOutside:
        this.args.inertOutside === undefined
          ? this.root?.args.inertOutside
          : this.args.inertOutside,
      nativeFocusScrollPrevention: this.args.nativeFocusScrollPrevention,
      onClickOutside: this.args.onClickOutside,
      onDismissAutoFocus: this.args.onDismissAutoFocus,
      onEscapeKeyDown: this.args.onEscapeKeyDown,
      onFocusInside: this.args.onFocusInside,
      onPresentAutoFocus: this.args.onPresentAutoFocus,
      onTravel: this.args.onTravel,
      onTravelEnd: this.args.onTravelEnd,
      onTravelRangeChange: this.args.onTravelRangeChange,
      onTravelStart: this.args.onTravelStart,
      onTravelStatusChange: this.args.onTravelStatusChange,
      snapOutAcceleration: this.args.snapOutAcceleration,
      snapToEndDetentsAcceleration: this.args.snapToEndDetentsAcceleration,
      steppingAnimationSettings: this.args.steppingAnimationSettings,
      swipe: this.args.swipe,
      swipeDismissal: this.args.swipeDismissal,
      swipeOvershoot: this.args.swipeOvershoot,
      swipeTrap: this.args.swipeTrap,
      tracks: this.args.tracks,
    };
  }

  get showBottomColorHint() {
    return (this.args.bottomColorHint ?? true) && capabilities.isWebKit;
  }

  get shouldRender() {
    return (
      this.args.shouldRenderView ??
      this.args.sheet?.shouldRenderView ??
      this.args.sheet?.isPresented ??
      false
    );
  }

  configureSheetController(
    sheet: Controller,
    configuration = this.configuration
  ) {
    if (
      sheet === this.#lastSheet &&
      configuration === this.#lastConfiguration
    ) {
      return;
    }

    this.#lastSheet = sheet;
    this.#lastConfiguration = configuration;
    untrack(() => sheet?.configure(configuration));
  }

  <template>
    {{#if this.shouldRender}}
      <div
        aria-describedby={{@sheet.describedById}}
        aria-labelledby={{@sheet.labelledById}}
        ...attributes
        id={{@sheet.id}}
        role={{@sheet.role}}
        tabindex="-1"
        {{this.configureSheet @sheet this.configuration}}
        {{nativeFocusScrollPrevention @sheet.nativeFocusScrollPrevention}}
        {{registerSheetElement @sheet.registerView @sheet.unregisterView}}
        {{on "focus" @sheet.handleFocus capture=true}}
        {{mergeSheetAttributes
          "view"
          @sheet.tracks
          (if @sheet.isClosed "closed")
          (unless @sheet.inertOutside "no-pointer-events")
          @sheet.effectiveSwipeTrapClass
          (concat "staging-" @sheet.staging)
          (if @sheet.isStackAnimating "animating")
          "sheet-root"
          (if @sheet.gestures.stuck "overshoot-active")
        }}
      >
        <div
          data-d-sheet={{concatClass
            "primary-scroll-trap"
            "scroll-trap-root"
            @sheet.primaryScrollTrapAxisClass
            @sheet.tracks
            (unless @sheet.inertOutside "no-pointer-events")
            (if @sheet.scrollContainerShouldBePassThrough "pass-through")
            (if
              @sheet.isScrollTrapActive
              "scroll-trap-active"
              "scroll-trap-inactive"
            )
            "scroll-trap-optimised"
            "scroll-trap-marker"
            "scroll-trap-end"
          }}
          {{scrollTrapModifier @sheet.isScrollTrapActive}}
        >
          <div data-d-sheet="scroll-trap-stabilizer">
            {{yield
              (hash
                Backdrop=(component Backdrop sheet=@sheet)
                Content=(component Content sheet=@sheet)
              )
            }}
          </div>
        </div>
        <div
          data-d-sheet={{concatClass
            "scroll-trap-root"
            "secondary-scroll-trap"
            "no-pointer-events"
            (if @sheet.scrollContainerShouldBePassThrough "pass-through")
            "scroll-trap-active"
            "scroll-both"
            "scroll-trap-marker"
            "scroll-trap-end"
          }}
          {{scrollTrapModifier true}}
        ></div>
        {{#if this.showBottomColorHint}}
          <div data-d-sheet="bottom-color-fade"></div>
          <div data-d-sheet="bottom-color-border"></div>
        {{/if}}
      </div>
    {{/if}}
  </template>
}
