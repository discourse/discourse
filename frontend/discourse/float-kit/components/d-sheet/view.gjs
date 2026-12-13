import Component from "@glimmer/component";
import { cached } from "@glimmer/tracking";
import { untrack } from "@glimmer/validator";
import { registerDestructor } from "@ember/destroyable";
import { concat } from "@ember/helper";
import { cancel, schedule } from "@ember/runloop";
import { modifier } from "ember-modifier";
import { capabilities } from "discourse/services/capabilities";
import concatClass from "discourse/ui-kit/helpers/d-concat-class";
import mergeSheetAttributes from "../../modifiers/merge-sheet-attributes.js";
import nativeFocusScrollPrevention from "../d-scroll/native-focus-scroll-prevention.js";
import Backdrop from "./backdrop.gjs";
import Content from "./content.gjs";
import registerSheetElement from "./register-sheet-element.js";
import { scrollTrapModifier } from "./scroll-trap-modifier.js";

export default class View extends Component {
  configureSheet = modifier((_element, [sheet, configuration]) => {
    this.configureSheetController(sheet, configuration);
  });
  #lastSheet;
  #lastConfiguration;

  constructor(owner, args) {
    super(owner, args);

    this.configureSheetController(this.args.sheet);

    const root = this.args.sheet?.rootComponent;
    if (!root) {
      return;
    }

    let registration = schedule("afterRender", () => {
      if (this.isDestroying || root.isDestroying) {
        return;
      }

      registration = null;
      root.registerViewConfigurationProvider(this);
    });

    registerDestructor(this, () => {
      if (registration) {
        cancel(registration);
      } else {
        root.unregisterViewConfigurationProvider(this);
      }
    });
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
          ? this.args.sheet?.rootComponent?.args.inertOutside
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

  configureSheetController(sheet, configuration = this.configuration) {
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
          (if @sheet.state.openness.isClosed "closed")
          (unless @sheet.inertOutside "no-pointer-events")
          @sheet.effectiveSwipeTrapClass
          (concat "staging-" @sheet.state.staging.current)
          (if @sheet.isStackAnimating "animating")
          "sheet-root"
          (if
            (or @sheet.state.stuck.isFront @sheet.state.stuck.isBack)
            "overshoot-active"
          )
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
