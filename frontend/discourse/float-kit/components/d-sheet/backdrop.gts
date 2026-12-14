import Component from "@glimmer/component";
import { cached } from "@glimmer/tracking";
import { guidFor } from "@ember/object/internals";
import { service } from "@ember/service";
import { modifier } from "ember-modifier";
import type ThemeColorManager from "discourse/float-kit/services/theme-color-manager";
import { capabilities } from "discourse/services/capabilities";
import mergeSheetAttributes from "../../modifiers/merge-sheet-attributes.ts";
import type Controller from "./controller.js";
import Outlet from "./outlet.gts";
import type { OutletArgs } from "./types.ts";

type Opacity = (event: { progress: number }) => number;

const DEFAULT_BACKDROP_TRAVEL_ANIMATION = {
  opacity: ({ progress }: { progress: number }) =>
    Math.min(progress * 0.33, 0.33),
};

export default class Backdrop extends Component<{
  Element: HTMLDivElement;
  Args: OutletArgs & {
    /** Include the backdrop in the swipe target. */
    swipeable?: boolean;
    /** Blend the page theme color with the backdrop on supported browsers. */
    themeColorDimming?: "auto" | false;
  };
  Blocks: { default: [] };
}> {
  @service declare themeColorManager: ThemeColorManager;

  syncBackdrop = modifier(
    (
      backdropElement: HTMLDivElement,
      [sheet, swipeable = true]: [Controller, boolean?]
    ) => {
      sheet.registerBackdrop(backdropElement, swipeable);
      // TODO(typescript-pending): Controller infers the optional backdrop parameter as null.
      const controller = sheet as {
        unregisterBackdrop(element?: HTMLElement | null): void;
      };
      return () => controller.unregisterBackdrop(backdropElement);
    }
  );
  syncThemeColorDimming = modifier(
    (
      backdropElement: HTMLDivElement,
      [sheet, opacityFn]: [Controller, Opacity | null]
    ) => {
      if (
        !opacityFn ||
        !this.themeColorManager.getAndStoreUnderlyingThemeColorAsRGBArray()
      ) {
        return;
      }

      const dimmingOverlayId = guidFor(this);
      const backgroundColor =
        window.getComputedStyle(backdropElement).backgroundColor ||
        "rgb(0,0,0)";

      const overlay = this.themeColorManager.updateThemeColorDimmingOverlay({
        abortRemoval: true,
        dimmingOverlayId,
        color: backgroundColor,
        alpha: this.#themeColorDimmingAlpha,
      });

      const unregisterTravelAnimation = sheet.registerTravelAnimation({
        callback: (progress: number) => {
          const opacity = opacityFn({ progress });
          this.#themeColorDimmingAlpha = opacity;
          backdropElement.style.setProperty("opacity", String(opacity));
          this.themeColorManager.updateThemeColorDimmingOverlayAlphaValue(
            overlay,
            opacity
          );
        },
      });

      return () => {
        unregisterTravelAnimation();
        this.themeColorManager.removeThemeColorDimmingOverlay(dimmingOverlayId);
      };
    }
  );
  #themeColorDimmingAlpha = 0;

  @cached
  get _travelAnimation() {
    const merged = {
      ...DEFAULT_BACKDROP_TRAVEL_ANIMATION,
      ...this.args.travelAnimation,
    };

    if (Array.isArray(merged.opacity)) {
      const [start, end] = merged.opacity;
      merged.opacity = ({ progress }) => start + (end - start) * progress;
    }

    return merged;
  }

  @cached
  get _dimmedTravelAnimation() {
    return { ...this._travelAnimation, opacity: "ignore" };
  }

  get dimmingOpacity() {
    const { opacity } = this._travelAnimation;
    return this.args.themeColorDimming === "auto" &&
      capabilities.isWebKit &&
      !capabilities.isStandaloneWithBlackTranslucent &&
      this.args.sheet.isPresented &&
      typeof opacity === "function"
      ? opacity
      : null;
  }

  get outletTravelAnimation() {
    return this.dimmingOpacity
      ? this._dimmedTravelAnimation
      : this._travelAnimation;
  }

  <template>
    {{#if @sheet}}
      <Outlet
        ...attributes
        @sheet={{@sheet}}
        @stackingAnimation={{@stackingAnimation}}
        @travelAnimation={{this.outletTravelAnimation}}
        {{this.syncBackdrop @sheet @swipeable}}
        {{this.syncThemeColorDimming @sheet this.dimmingOpacity}}
        {{mergeSheetAttributes
          "backdrop"
          (if @sheet.scrollContainerShouldBePassThrough "no-pointer-events")
        }}
      >
        {{yield}}
      </Outlet>
    {{/if}}
  </template>
}
