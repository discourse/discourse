import { registerDestructor } from "@ember/destroyable";
import type Owner from "@ember/owner";
import Modifier, { type ArgsFor } from "ember-modifier";
import InlineStyles from "discourse/float-kit/lib/inline-styles";
import type SheetStackRegistry from "discourse/float-kit/services/sheet-stack-registry";
import { createTweenFunction } from "./animation.js";
import { normalizeOutletAnimationConfig } from "./outlet-animation-config.js";
import type { AnimationFrame, OutletAnimation } from "./types.ts";

type StyleMap = Map<string, string>;
type Registration = Parameters<
  SheetStackRegistry["registerStackingAnimation"]
>[1];

interface AnimationTarget {
  isPresented?: boolean;
  stackId: string | null;
  sheetStackRegistry: SheetStackRegistry | null;
  registerTravelAnimation?(animation: Registration): () => void;
  registerStackingAnimation(animation: Registration): () => void;
}

type Target = AnimationTarget | null | undefined;
type Animation = OutletAnimation | null | undefined;

interface Signature {
  Element: HTMLElement;
  Args: {
    Positional: [sheet: Target, travel: Animation, stacking: Animation];
    Named: { stackOutlet?: boolean };
  };
}

function isTravelActive(sheet: Target, stackOutlet: boolean) {
  return Boolean(!stackOutlet && sheet?.isPresented);
}

function isStackingActive(sheet: Target) {
  const stackId = sheet?.stackId;
  return Boolean(
    stackId && sheet.sheetStackRegistry?.hasMountedSheets(stackId)
  );
}

export default class OutletAnimationModifier extends Modifier<Signature> {
  #animatedProperties = new Set<string>();
  #cleanupFns: (() => void)[] = [];
  #element: HTMLElement | null = null;
  #styles!: InlineStyles;
  #sheet: Target = null;
  #stackingAnimation: Animation = null;
  #stackingStaticStyles: StyleMap = new Map();
  #stackingStylesActive = false;
  #stackOutlet = false;
  #travelAnimation: Animation = null;
  #travelStaticStyles: StyleMap = new Map();
  #travelStylesActive = false;
  #willChangeProperties = new Set<string>();

  constructor(owner: Owner, args: ArgsFor<Signature>) {
    super(owner, args);
    registerDestructor(this, (instance) => instance.#cleanup());
  }

  modify(
    element: HTMLElement,
    [
      sheet,
      travelAnimation,
      stackingAnimation,
    ]: Signature["Args"]["Positional"],
    { stackOutlet = false }: Signature["Args"]["Named"]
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
      this.#registerAnimation(sheet, travelAnimation, "travel");
      this.#registerAnimation(sheet, stackingAnimation, "stacking");
    }

    this.#styles.restoreAll(this.#animatedProperties);
    this.#applyLifecycleStyles();
  }

  #registerAnimation(
    sheet: AnimationTarget,
    animationConfig: Animation,
    type: "travel" | "stacking"
  ) {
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
      callback(progress: number, tween: AnimationFrame["tween"]) {
        const params = {
          progress,
          tween: tween || createTweenFunction(progress),
        };
        for (const [property, animate] of styleTemplates) {
          styles.set(property, animate(params));
        }
      },
      persistStyle: (property: string, value: string | number) =>
        styles.set(property, value),
      restorePersistedStyles: () =>
        this.#restorePersistedStyles(styles, animatedProperties),
    };

    if (type === "travel") {
      this.#travelStaticStyles = staticStyles;
      this.#cleanupFns.push(sheet.registerTravelAnimation!(animation));
    } else {
      this.#stackingStaticStyles = staticStyles;
      this.#cleanupFns.push(sheet.registerStackingAnimation(animation));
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

  #applyStaticStyles(staticStyles: StyleMap) {
    for (const [property, value] of staticStyles) {
      this.#styles.set(property, value);
    }
  }

  #restorePersistedStyles(
    styles: InlineStyles,
    properties: ReadonlySet<string>
  ) {
    for (const property of properties) {
      styles.restore(property);
    }

    const travelStylesActive = isTravelActive(this.#sheet, this.#stackOutlet);
    const stackingStylesActive = isStackingActive(this.#sheet);

    for (const property of properties) {
      if (travelStylesActive && this.#travelStaticStyles.has(property)) {
        styles.set(property, this.#travelStaticStyles.get(property)!);
      }

      if (stackingStylesActive && this.#stackingStaticStyles.has(property)) {
        styles.set(property, this.#stackingStaticStyles.get(property)!);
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
