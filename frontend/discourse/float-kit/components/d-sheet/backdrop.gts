import Component from "@glimmer/component";
import { cached } from "@glimmer/tracking";
import { guidFor } from "@ember/object/internals";
import { service } from "@ember/service";
import { modifier } from "ember-modifier";
import type ThemeColorManager from "discourse/float-kit/services/theme-color-manager";
import { capabilities } from "discourse/services/capabilities";
import mergeSheetAttributes from "../../modifiers/merge-sheet-attributes.ts";
import { createTweenFunction } from "./animation.ts";
import type Controller from "./controller.ts";
import Outlet from "./outlet.gts";
import { animationProperties } from "./outlet-animation-config.ts";
import type {
  AnimationProperties,
  AnimationTemplate,
  OutletArgs,
} from "./types.ts";

const DEFAULT_BACKDROP_TRAVEL_ANIMATION = {
  opacity: ({ progress }: { progress: number }) =>
    Math.min(progress * 0.33, 0.33),
};

function metaContent(name: string) {
  return (
    document.querySelector<HTMLMetaElement>(`meta[name="${name}"]`)?.content ??
    ""
  );
}

function isStandaloneWithBlackTranslucent(): boolean {
  if (!window.navigator.standalone) {
    return false;
  }
  return (
    metaContent("viewport").includes("viewport-fit=cover") &&
    metaContent("apple-mobile-web-app-capable") === "yes" &&
    metaContent("apple-mobile-web-app-status-bar-style") === "black-translucent"
  );
}

function opacityValue(value: number | string) {
  return typeof value === "string" && value.trim().endsWith("%")
    ? Number(value.trim().slice(0, -1)) / 100
    : Number(value);
}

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
      return () => sheet.unregisterBackdrop(backdropElement);
    }
  );
  syncThemeColorDimming = modifier(
    (
      backdropElement: HTMLDivElement,
      [sheet, opacityFn]: [Controller, AnimationTemplate | null]
    ) => {
      if (!opacityFn) {
        return;
      }

      // The outlet delegates opacity here even when the page color is unsupported.
      const dimmingOverlayId = guidFor(this);
      const overlay =
        this.themeColorManager.getAndStoreUnderlyingThemeColorAsRGBArray() &&
        this.themeColorManager.updateThemeColorDimmingOverlay({
          abortRemoval: true,
          dimmingOverlayId,
          color:
            window.getComputedStyle(backdropElement).backgroundColor ||
            "rgb(0,0,0)",
          alpha: this.#themeColorDimmingAlpha,
        });

      const unregisterTravelAnimation = sheet.registerTravelAnimation({
        callback: (progress, tween = createTweenFunction(progress)) => {
          const opacity = opacityFn({ progress, tween });
          backdropElement.style.setProperty("opacity", String(opacity));
          this.#themeColorDimmingAlpha =
            typeof opacity === "number"
              ? opacity
              : Number(window.getComputedStyle(backdropElement).opacity);
          if (overlay) {
            this.themeColorManager.updateThemeColorDimmingOverlayAlphaValue(
              overlay,
              this.#themeColorDimmingAlpha
            );
          }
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
  get _travelAnimation(): AnimationProperties {
    const merged: AnimationProperties = {
      ...DEFAULT_BACKDROP_TRAVEL_ANIMATION,
      ...animationProperties(this.args.travelAnimation),
    };

    if (Array.isArray(merged.opacity)) {
      const [from, to] = merged.opacity;
      const start = opacityValue(from);
      const end = opacityValue(to);
      merged.opacity =
        Number.isFinite(start) && Number.isFinite(end)
          ? ({ progress }) => start + (end - start) * progress
          : ({ tween }) => tween(from, to);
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
      !isStandaloneWithBlackTranslucent() &&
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
        {{mergeSheetAttributes
          "backdrop"
          (if @sheet.scrollContainerShouldBePassThrough "no-pointer-events")
        }}
        {{this.syncThemeColorDimming @sheet this.dimmingOpacity}}
      >
        {{yield}}
      </Outlet>
    {{/if}}
  </template>
}
