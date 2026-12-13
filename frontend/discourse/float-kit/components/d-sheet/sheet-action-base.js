import Component from "@glimmer/component";
import { service } from "@ember/service";
import { processBehavior } from "discourse/float-kit/lib/behavior-handler";

export default class SheetActionBase extends Component {
  @service sheetLayerStore;

  handleClick = (event) => {
    const behavior = processBehavior({
      nativeEvent: event,
      defaultBehavior: { forceFocus: true, runAction: true },
      handler: this.args.onPress,
    });

    if (behavior.forceFocus) {
      event.currentTarget?.focus({ preventScroll: true });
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
    const { detent, direction } = this.args.action ?? {};
    if (detent != null) {
      this.sheet?.stepToDetent(detent);
    } else if (direction === "down") {
      this.sheet?.stepDown();
    } else {
      this.sheet?.step();
    }
  }
}
