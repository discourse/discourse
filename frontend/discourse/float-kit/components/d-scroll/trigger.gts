import Component from "@glimmer/component";
import { action } from "@ember/object";
import {
  type PressHandler,
  processPress,
} from "discourse/float-kit/lib/behavior-handler";
import DButton from "discourse/ui-kit/d-button";
import type {
  default as ScrollController,
  ScrollOptions,
} from "./controller.ts";

interface TriggerArgs {
  /** Scroll controller yielded by the root. */
  controller?: ScrollController;
  /** Absolute position or relative offset on the active axis. */
  action?: ScrollOptions & { type: "scroll-to" | "scroll-by" };
  /** Yield the click handler for a custom control. */
  asChild?: boolean;
  /** Customize focus and whether the action should run. */
  onPress?: PressHandler;
  /** Handle a click that did not run a scroll action. */
  onClick?: (event: MouseEvent) => void;
}

export default class DScrollTrigger extends Component<{
  Element: HTMLButtonElement | HTMLAnchorElement;
  Args: TriggerArgs;
  Blocks: { default: [trigger?: { handlePress: (event: MouseEvent) => void }] };
}> {
  @action
  handleClick(event: MouseEvent) {
    if (processPress(event, this.args.onPress) && this.#executeAction()) {
      return;
    }

    this.args.onClick?.(event);
  }

  #executeAction() {
    const { action: scrollAction, controller } = this.args;
    if (!scrollAction || !controller) {
      return false;
    }

    const { type, progress, distance, animationSettings } = scrollAction;

    const options = { progress, distance, animationSettings };
    if (type === "scroll-to") {
      controller.scrollTo(options);
    } else if (type === "scroll-by") {
      controller.scrollBy(options);
    } else {
      return false;
    }

    return true;
  }

  <template>
    {{#if @asChild}}
      {{yield (hash handlePress=this.handleClick)}}
    {{else}}
      <DButton
        class="btn-default"
        ...attributes
        {{on "click" this.handleClick}}
      >
        {{yield}}
      </DButton>
    {{/if}}
  </template>
}
