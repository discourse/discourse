import Component from "@glimmer/component";
import { service } from "@ember/service";
import {
  type BehaviorHandler,
  processBehavior,
} from "discourse/float-kit/lib/behavior-handler";
import type SheetLayerStore from "discourse/float-kit/services/sheet-layer-store";
import type { OutletArgs } from "./types.ts";

type SheetAction = "present" | "dismiss" | "step";

interface ActionArgs extends Partial<OutletArgs> {
  /** Target a sheet root by its public component ID. */
  forComponent?: string;
  /** Present, dismiss, or move to the requested detent. */
  action?:
    | SheetAction
    | { type: SheetAction; detent?: number; direction?: "up" | "down" };
  /** Override focus or action handling for a press. */
  onPress?: BehaviorHandler<"forceFocus" | "runAction", MouseEvent>;
  /** Called after the press has been handled. */
  onClick?: (event: MouseEvent) => void;
}

export default class SheetActionBase extends Component<{
  Element: HTMLButtonElement | HTMLAnchorElement;
  Args: ActionArgs;
  Blocks: { default: [] };
}> {
  @service declare sheetLayerStore: SheetLayerStore;

  handleClick = (event: MouseEvent) => {
    const behavior = processBehavior({
      nativeEvent: event,
      defaultBehavior: { forceFocus: true, runAction: true },
      handler: this.args.onPress,
    });

    if (behavior.forceFocus) {
      (event.currentTarget as HTMLElement | null)?.focus({
        preventScroll: true,
      });
    }

    if (behavior.runAction) {
      this.executeAction(event);
    }

    this.args.onClick?.(event);
  };

  get defaultAction() {
    return "present";
  }

  get targetRoot() {
    if (this.args.forComponent) {
      return this.sheetLayerStore.getRootByComponentId(this.args.forComponent);
    }
    return undefined;
  }

  get sheet() {
    return this.targetRoot?.sheet ?? this.args.sheet;
  }

  get root() {
    return this.targetRoot ?? this.sheet?.rootComponent;
  }

  get actionType() {
    const { action = this.defaultAction } = this.args;
    return action && typeof action === "object" ? action.type : action;
  }

  get sheetId() {
    return this.sheet?.id;
  }

  executeAction(event?: MouseEvent): void;
  executeAction() {
    if (this.actionType === "dismiss") {
      if (this.root) {
        this.root.dismiss();
      } else {
        this.sheet?.requestDismiss();
      }
    } else if (this.actionType === "step") {
      this.#step();
    }
  }

  #step() {
    const { detent, direction } = (this.args.action ?? {}) as {
      detent?: number;
      direction?: string;
    };
    if (detent != null) {
      this.sheet?.stepToDetent(detent);
    } else if (direction === "down") {
      this.sheet?.stepDown();
    } else {
      this.sheet?.step();
    }
  }
}
