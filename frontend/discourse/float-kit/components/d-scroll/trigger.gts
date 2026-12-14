import Component from "@glimmer/component";
import { action } from "@ember/object";
import {
  type BehaviorHandler,
  processBehavior,
} from "discourse/float-kit/lib/behavior-handler";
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
  onPress?: BehaviorHandler<"forceFocus" | "runAction", MouseEvent>;
  /** Handle a click that did not run a scroll action. */
  onClick?: (event: MouseEvent) => void;
}

export default class DScrollTrigger extends Component<{
  Element: HTMLButtonElement;
  Args: TriggerArgs;
  Blocks: { default: [trigger?: { handlePress: (event: MouseEvent) => void }] };
}> {
  @action
  handleClick(event: MouseEvent) {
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

    if (behavior.runAction && this.#executeAction()) {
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
      <button type="button" ...attributes {{on "click" this.handleClick}}>
        {{yield}}
      </button>
    {{/if}}
  </template>
}
