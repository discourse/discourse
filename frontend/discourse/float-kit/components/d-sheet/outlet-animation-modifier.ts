import { registerDestructor } from "@ember/destroyable";
import type Owner from "@ember/owner";
import Modifier, { type ArgsFor } from "ember-modifier";
import InlineStyles from "discourse/float-kit/lib/inline-styles";
import type SheetStackRegistry from "discourse/float-kit/services/sheet-stack-registry";
import { createTweenFunction } from "./animation.ts";
import { normalizeOutletAnimationConfig } from "./outlet-animation-config.ts";
import type {
  AnimationFrame,
  AnimationRegistration,
  OutletAnimation,
} from "./types.ts";

interface AnimationBinding {
  config: OutletAnimation;
  animatedProperties: ReadonlySet<string>;
  staticStyles: ReadonlyMap<string, string>;
  willChangeProperties: ReadonlySet<string>;
  release(): void;
}

interface AnimationTarget {
  isPresented?: boolean;
  stackId: string | null;
  sheetStackRegistry: SheetStackRegistry | null;
  registerTravelAnimation?(animation: AnimationRegistration): () => void;
  registerStackingAnimation(animation: AnimationRegistration): () => void;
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
  #element: HTMLElement | null = null;
  #styles!: InlineStyles;
  #sheet: Target = null;
  #stacking?: AnimationBinding;
  #stackingStylesActive = false;
  #stackOutlet = false;
  #travel?: AnimationBinding;
  #travelStylesActive = false;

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
    const travelChanged =
      targetChanged || (travelAnimation ?? undefined) !== this.#travel?.config;
    const stackingChanged =
      targetChanged ||
      (stackingAnimation ?? undefined) !== this.#stacking?.config;

    if (
      !travelChanged &&
      !stackingChanged &&
      stackOutlet === this.#stackOutlet &&
      travelStylesActive === this.#travelStylesActive &&
      stackingStylesActive === this.#stackingStylesActive
    ) {
      return;
    }

    if (targetChanged) {
      this.#cleanup();
      this.#styles = new InlineStyles(element.style);
    }

    this.#element = element;
    this.#sheet = sheet;
    this.#stackOutlet = stackOutlet;
    this.#travelStylesActive = travelStylesActive;
    this.#stackingStylesActive = stackingStylesActive;

    if (!sheet) {
      return;
    }

    if (travelChanged) {
      this.#travel?.release();
      this.#travel = this.#registerAnimation(sheet, travelAnimation, "travel");
    }

    if (stackingChanged) {
      this.#stacking?.release();
      this.#stacking = this.#registerAnimation(
        sheet,
        stackingAnimation,
        "stacking"
      );
    }

    this.#applyLifecycleStyles();
  }

  #registerAnimation(
    sheet: AnimationTarget,
    animationConfig: Animation,
    type: "travel" | "stacking"
  ): AnimationBinding | undefined {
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

    const styles = this.#styles;
    const lifetime = new AbortController();
    const animation = {
      target: this.#element,
      signal: lifetime.signal,
      config: animationConfig,
      animatedProperties,
      templates,
      callback(progress: number, tween?: AnimationFrame["tween"]) {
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
      restorePersistedStyles: () => {
        for (const property of animatedProperties) {
          styles.restore(property);
        }
        this.#applyStaticStyles(animatedProperties);
      },
    };

    const unregister =
      type === "travel"
        ? sheet.registerTravelAnimation!(animation)
        : sheet.registerStackingAnimation(animation);

    return {
      config: animationConfig,
      animatedProperties,
      staticStyles,
      willChangeProperties,
      release() {
        lifetime.abort();
        unregister();
      },
    };
  }

  #applyLifecycleStyles() {
    const animatedProperties = new Set([
      ...(this.#travel?.animatedProperties ?? []),
      ...(this.#stacking?.animatedProperties ?? []),
    ]);
    this.#styles.restoreAll(animatedProperties);
    this.#applyStaticStyles();

    const willChangeActive = this.#stackOutlet
      ? this.#stackingStylesActive
      : this.#travelStylesActive;
    const properties = new Set([
      ...(this.#travel?.willChangeProperties ?? []),
      ...(this.#stacking?.willChangeProperties ?? []),
    ]);
    if (willChangeActive && properties.size) {
      const originalWillChange = this.#styles.originalValue("will-change");
      const animationWillChange = [...properties].join(", ");
      const willChange = originalWillChange
        ? `${animationWillChange}, ${originalWillChange}`
        : animationWillChange;

      this.#styles.set("will-change", willChange);
    }
  }

  #applyStaticStyles(properties?: ReadonlySet<string>) {
    const apply = (binding: AnimationBinding) => {
      for (const [property, value] of binding.staticStyles) {
        if (!properties || properties.has(property)) {
          this.#styles.set(property, value);
        }
      }
    };
    if (this.#travel && isTravelActive(this.#sheet, this.#stackOutlet)) {
      apply(this.#travel);
    }
    if (this.#stacking && isStackingActive(this.#sheet)) {
      apply(this.#stacking);
    }
  }

  #cleanup() {
    this.#travel?.release();
    this.#stacking?.release();
    this.#travel = undefined;
    this.#stacking = undefined;
    this.#styles?.restoreAll();
  }
}
