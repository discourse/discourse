import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { concat } from "@ember/helper";
import { action } from "@ember/object";
import { trackedSet } from "@ember/reactive/collections";
import { trustHTML } from "@ember/template";
import { modifier } from "ember-modifier";
import DDefaultToast from "discourse/float-kit/components/d-default-toast";
import type DToastInstance from "discourse/float-kit/lib/d-toast-instance";
import dConcatClass from "discourse/ui-kit/helpers/d-concat-class";
import SheetContent from "../d-sheet/content.gts";
import SheetPortal from "../d-sheet/portal.gts";
import SheetRoot from "../d-sheet/root.gts";
import SheetSpecialWrapperContent from "../d-sheet/special-wrapper/content.gts";
import SheetSpecialWrapperRoot from "../d-sheet/special-wrapper/root.gts";
import SheetView from "../d-sheet/view.gts";

export interface DToastSignature {
  Args: {
    /** The toast instance to render. */
    toast: DToastInstance;
    /** Visible toasts in stacking order, excluding those already dismissing. */
    presentedToasts?: readonly DToastInstance[];
    /** Position among mounted toasts, including those still animating out. */
    stackIndex?: number;
    /** Called when the sheet transitions between travel states. */
    onTravelStatusChange?: (status: string) => void;
  };
}

export default class DToast extends Component<DToastSignature> {
  setStackOrder = modifier((element: HTMLElement) => {
    element.style.setProperty("--z-index", String(this.args.stackIndex ?? 0));
  });

  measureHeight = modifier((element: HTMLElement) => {
    if (!this.isFront) {
      return;
    }

    const { toast } = this.args;
    const measure = () => {
      toast.height = element.offsetHeight;
    };
    const observer = new ResizeObserver(measure);
    observer.observe(element);
    measure();

    return () => {
      observer.disconnect();
      toast.height = 0;
    };
  });

  #hovered = tracked(false);
  #touches = trackedSet<number>();
  #travelStatus = tracked("idleOutside");

  get presented() {
    return !this.args.toast.dismissed;
  }

  get isFront() {
    const front = this.args.presentedToasts?.at(-1);
    return this.presented && (!front || this.args.toast === front);
  }

  get innerStyles() {
    const { presentedToasts, toast } = this.args;
    const distance =
      this.presented && presentedToasts
        ? presentedToasts.length - 1 - presentedToasts.indexOf(toast)
        : 0;
    return trustHTML(`--distance-from-front: ${distance}`);
  }

  get clampingStyles() {
    const height = this.isFront ? 0 : this.args.presentedToasts?.at(-1)?.height;
    return height
      ? trustHTML(`max-height: ${height}px; overflow: hidden;`)
      : trustHTML("");
  }

  get enteringAnimationSettings() {
    return this.isFront ? null : { contentMove: false, duration: 400 };
  }

  get toastContainer() {
    return document.querySelector(".fk-d-toasts");
  }

  get #isPaused() {
    return (
      !this.isFront ||
      this.#hovered.value ||
      this.#touches.size > 0 ||
      this.#travelStatus.value !== "idleInside"
    );
  }

  get needsHiddenTimer() {
    const { autoClose, component, showProgressBar } = this.args.toast.options;
    return autoClose && (!showProgressBar || component !== DDefaultToast);
  }

  get progressBarStyle() {
    const styles = [
      `animation-duration: ${this.args.toast.duration}ms`,
      `animation-play-state: ${this.#isPaused ? "paused" : "running"}`,
    ];

    return trustHTML(styles.join("; "));
  }

  @action
  handleProgressComplete(event: AnimationEvent) {
    if (
      event.animationName === "d-toast-progress" &&
      this.args.toast.options.autoClose &&
      !this.#isPaused
    ) {
      this.handlePresentedChange(false);
    }
  }

  @action
  handleTravelStatusChange(status: string) {
    this.#travelStatus.value = status;

    if (status === "idleOutside") {
      this.#hovered.value = false;
      this.#touches.clear();
    }

    this.args.onTravelStatusChange?.(status);
  }

  @action
  handleTouch({ pointerType, pointerId, type }: PointerEvent) {
    if (pointerType !== "touch") {
      return;
    }

    if (type === "pointerdown") {
      this.#touches.add(pointerId);
    } else {
      this.#touches.delete(pointerId);
    }
  }

  @action
  handleHover(event: PointerEvent) {
    if (event.pointerType === "mouse") {
      this.#hovered.value = event.type === "pointerenter";
    }
  }

  @action
  handlePresentedChange(presented: boolean) {
    this.args.toast.dismissed = !presented;
  }

  <template>
    {{! eslint-disable ember/template-no-pointer-down-event-binding }}
    <SheetRoot
      @inertOutside={{false}}
      @onClosed={{@toast.close}}
      @onPresentedChange={{this.handlePresentedChange}}
      @presented={{this.presented}}
      as |sheet|
    >
      <SheetPortal @container={{this.toastContainer}}>
        <SheetView
          class={{dConcatClass
            "d-toast d-toast--top"
            (if
              @toast.options.data.theme
              (concat "d-toast--" @toast.options.data.theme)
            )
            @toast.options.class
          }}
          inert={{unless this.isFront true}}
          @bottomColorHint={{false}}
          @contentPlacement="top"
          @enteringAnimationSettings={{this.enteringAnimationSettings}}
          @onClickOutside={{hash dismiss=false stopOverlayPropagation=false}}
          @onEscapeKeyDown={{hash
            dismiss=this.isFront
            stopOverlayPropagation=this.isFront
          }}
          @onPresentAutoFocus={{hash focus=false}}
          @onTravelStatusChange={{this.handleTravelStatusChange}}
          @sheet={{sheet}}
          {{this.setStackOrder}}
        >
          <SheetContent @sheet={{sheet}} as |ContentTag|>
            <SheetSpecialWrapperRoot
              class="d-toast__content"
              @sheet={{sheet}}
              @tag={{ContentTag}}
            >
              <SheetSpecialWrapperContent
                class="d-toast__inner-content"
                data-front={{if this.isFront "true" "false"}}
                data-presented={{if this.presented "true" "false"}}
                style={{this.innerStyles}}
                {{on "pointerenter" this.handleHover}}
                {{on "pointerleave" this.handleHover}}
                {{on "pointerdown" this.handleTouch}}
                {{on "pointerup" this.handleTouch}}
                {{on "pointercancel" this.handleTouch}}
              >
                {{#if this.needsHiddenTimer}}
                  <div
                    class="fk-d-default-toast__progress-bar --hidden"
                    style={{this.progressBarStyle}}
                    {{on "animationend" this.handleProgressComplete}}
                  ></div>
                {{/if}}
                <@toast.options.component
                  style={{this.clampingStyles}}
                  @close={{sheet.requestDismiss}}
                  @data={{@toast.options.data}}
                  @isFront={{this.isFront}}
                  @onProgressComplete={{this.handleProgressComplete}}
                  @progressBarStyle={{this.progressBarStyle}}
                  @toast={{@toast}}
                  {{this.measureHeight}}
                />
              </SheetSpecialWrapperContent>
            </SheetSpecialWrapperRoot>
          </SheetContent>
        </SheetView>
      </SheetPortal>
    </SheetRoot>
  </template>
}
