import { registerDestructor } from "@ember/destroyable";
import Modifier from "ember-modifier";
import InlineStyles from "discourse/float-kit/lib/inline-styles";
import { createTweenFunction } from "./animation.js";
import { normalizeOutletAnimationConfig } from "./outlet-animation-config.js";

function isTravelActive(sheet, stackOutlet) {
  return Boolean(!stackOutlet && sheet?.state?.longRunning?.isActive);
}

function isStackingActive(sheet) {
  const stackId = sheet?.stackId;
  return Boolean(
    stackId && sheet.sheetStackRegistry?.stackingCounts.get(stackId) >= 1
  );
}

export default class OutletAnimationModifier extends Modifier {
  #animatedProperties = new Set();
  #cleanupFns = [];
  #element = null;
  #styles;
  #sheet = null;
  #stackingAnimation = null;
  #stackingStaticStyles = new Map();
  #stackingStylesActive = false;
  #stackOutlet = false;
  #travelAnimation = null;
  #travelStaticStyles = new Map();
  #travelStylesActive = false;
  #willChangeProperties = new Set();

  constructor(owner, args) {
    super(owner, args);
    registerDestructor(this, (instance) => instance.#cleanup());
  }

  modify(
    element,
    [sheet, travelAnimation, stackingAnimation],
    { stackOutlet = false }
  ) {
    const travelStylesActive = isTravelActive(sheet, stackOutlet);
    const stackingStylesActive = isStackingActive(sheet);
    const targetChanged = element !== this.#element || sheet !== this.#sheet;
    const configurationChanged =
      targetChanged ||
      travelAnimation !== this.#travelAnimation ||
      stackingAnimation !== this.#stackingAnimation ||
      stackOutlet !== this.#stackOutlet;
    const lifecycleChanged =
      travelStylesActive !== this.#travelStylesActive ||
      stackingStylesActive !== this.#stackingStylesActive;

    if (!configurationChanged && !lifecycleChanged) {
      return;
    }

    if (targetChanged) {
      this.#cleanup();
      this.#styles = new InlineStyles(element.style);
    } else if (configurationChanged) {
      this.#unregisterAnimations();
    }

    this.#element = element;
    this.#sheet = sheet;
    this.#travelAnimation = travelAnimation;
    this.#stackingAnimation = stackingAnimation;
    this.#stackOutlet = stackOutlet;
    this.#travelStylesActive = travelStylesActive;
    this.#stackingStylesActive = stackingStylesActive;

    if (!sheet) {
      return;
    }

    if (configurationChanged) {
      this.#registerAnimation(travelAnimation, "travel");
      this.#registerAnimation(stackingAnimation, "stacking");
    }

    this.#styles.restoreAll(this.#animatedProperties);
    this.#applyLifecycleStyles();
  }

  #registerAnimation(animationConfig, type) {
    if (!animationConfig) {
      return;
    }

    const {
      animatedProperties,
      staticStyles,
      styleTemplates,
      templates,
      willChangeProperties,
    } = normalizeOutletAnimationConfig(animationConfig);

    for (const property of willChangeProperties) {
      this.#willChangeProperties.add(property);
    }
    for (const property of animatedProperties) {
      this.#animatedProperties.add(property);
    }

    const styles = this.#styles;
    const animation = {
      target: this.#element,
      config: animationConfig,
      animatedProperties,
      templates,
      callback(progress, tween) {
        const params = {
          progress,
          tween: tween || createTweenFunction(progress),
        };
        for (const [property, animate] of styleTemplates) {
          styles.set(property, animate(params));
        }
      },
      persistStyle: (property, value) => styles.set(property, value),
      restorePersistedStyles: () =>
        this.#restorePersistedStyles(styles, animatedProperties),
    };

    if (type === "travel") {
      this.#travelStaticStyles = staticStyles;
      this.#cleanupFns.push(this.#sheet.registerTravelAnimation(animation));
    } else {
      this.#stackingStaticStyles = staticStyles;
      this.#cleanupFns.push(this.#sheet.registerStackingAnimation(animation));
    }
  }

  #applyLifecycleStyles() {
    if (this.#travelStylesActive) {
      this.#applyStaticStyles(this.#travelStaticStyles);
    }

    if (this.#stackingStylesActive) {
      this.#applyStaticStyles(this.#stackingStaticStyles);
    }

    const willChangeActive = this.#stackOutlet
      ? this.#stackingStylesActive
      : this.#travelStylesActive;

    if (willChangeActive && this.#willChangeProperties.size) {
      const originalWillChange = this.#styles.originalValue("will-change");
      const animationWillChange = [...this.#willChangeProperties].join(", ");
      const willChange = originalWillChange
        ? `${animationWillChange}, ${originalWillChange}`
        : animationWillChange;

      this.#styles.set("will-change", willChange);
    }
  }

  #applyStaticStyles(staticStyles) {
    for (const [property, value] of staticStyles) {
      this.#styles.set(property, value);
    }
  }

  #restorePersistedStyles(styles, properties) {
    for (const property of properties) {
      styles.restore(property);
    }

    const travelStylesActive = isTravelActive(this.#sheet, this.#stackOutlet);
    const stackingStylesActive = isStackingActive(this.#sheet);

    for (const property of properties) {
      if (travelStylesActive && this.#travelStaticStyles.has(property)) {
        styles.set(property, this.#travelStaticStyles.get(property));
      }

      if (stackingStylesActive && this.#stackingStaticStyles.has(property)) {
        styles.set(property, this.#stackingStaticStyles.get(property));
      }
    }
  }

  #unregisterAnimations() {
    for (const unregister of this.#cleanupFns) {
      unregister();
    }
    this.#cleanupFns = [];
    this.#travelStaticStyles.clear();
    this.#stackingStaticStyles.clear();
    this.#animatedProperties.clear();
    this.#willChangeProperties.clear();
  }

  #cleanup() {
    this.#unregisterAnimations();
    this.#styles?.restoreAll();
  }
}
