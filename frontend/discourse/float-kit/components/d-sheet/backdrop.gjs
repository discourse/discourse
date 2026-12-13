import Component from "@glimmer/component";
import { cached } from "@glimmer/tracking";
import { guidFor } from "@ember/object/internals";
import { service } from "@ember/service";
import { modifier } from "ember-modifier";
import { capabilities } from "discourse/services/capabilities";
import mergeSheetAttributes from "../../modifiers/merge-sheet-attributes.js";
import Outlet from "./outlet.gjs";

const DEFAULT_BACKDROP_TRAVEL_ANIMATION = {
  opacity: ({ progress }) => Math.min(progress * 0.33, 0.33),
};

export default class Backdrop extends Component {
  @service themeColorManager;

  syncBackdrop = modifier((backdropElement, [sheet, swipeable = true]) => {
    sheet.registerBackdrop(backdropElement, swipeable);
    return () => sheet.unregisterBackdrop(backdropElement);
  });
  syncThemeColorDimming = modifier((backdropElement, [sheet, opacityFn]) => {
    if (
      !opacityFn ||
      !this.themeColorManager.getAndStoreUnderlyingThemeColorAsRGBArray()
    ) {
      return;
    }

    const dimmingOverlayId = guidFor(this);
    const backgroundColor =
      window.getComputedStyle(backdropElement).backgroundColor || "rgb(0,0,0)";

    const overlay = this.themeColorManager.updateThemeColorDimmingOverlay({
      abortRemoval: true,
      dimmingOverlayId,
      color: backgroundColor,
      alpha: this.#themeColorDimmingAlpha,
    });

    const unregisterTravelAnimation = sheet.registerTravelAnimation({
      callback: (progress) => {
        const opacity = opacityFn({ progress });
        this.#themeColorDimmingAlpha = opacity;
        backdropElement.style.setProperty("opacity", opacity);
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
  });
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
      this.args.sheet.state.longRunning.isActive &&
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
