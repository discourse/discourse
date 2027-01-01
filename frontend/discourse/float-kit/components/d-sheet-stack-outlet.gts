import Component from "@glimmer/component";
import { cached } from "@glimmer/tracking";
import { service } from "@ember/service";
import type SheetStackRegistry from "discourse/float-kit/services/sheet-stack-registry";
import mergeSheetStackAttributes from "../modifiers/merge-sheet-stack-attributes.ts";
import outletAnimationModifier from "./d-sheet/outlet-animation-modifier.ts";
import type {
  AnimationRegistration,
  OutletAnimation,
} from "./d-sheet/types.ts";

export default class SheetStackOutlet extends Component<{
  Element: HTMLDivElement;
  Args: {
    /** Stack supplied by the contextual outlet. */
    stackId?: string;
    /** Explicit stack target for an external outlet. */
    forComponent?: string;
    /** CSS properties to animate as sheets cover this outlet. */
    stackingAnimation?: OutletAnimation;
  };
  Blocks: { default: [] };
}> {
  @service declare sheetStackRegistry: SheetStackRegistry;

  @cached
  get animationTarget() {
    const stackId = this.args.stackId ?? this.args.forComponent;

    if (!stackId || !this.sheetStackRegistry.stacks.has(stackId)) {
      return null;
    }

    return {
      sheetStackRegistry: this.sheetStackRegistry,
      stackId,
      registerStackingAnimation: (animation: AnimationRegistration) =>
        this.sheetStackRegistry.registerStackingAnimation(stackId, animation),
    };
  }

  get isAnimating() {
    const stackId = this.animationTarget?.stackId;
    return Boolean(stackId && this.sheetStackRegistry.isAnimating(stackId));
  }

  <template>
    <div
      ...attributes
      {{outletAnimationModifier
        this.animationTarget
        null
        @stackingAnimation
        stackOutlet=true
      }}
      {{mergeSheetStackAttributes "outlet" (if this.isAnimating "animating")}}
    >
      {{yield}}
    </div>
  </template>
}
