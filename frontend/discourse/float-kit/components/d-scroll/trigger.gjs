import Component from "@glimmer/component";
import { action } from "@ember/object";
import { processBehavior } from "discourse/float-kit/lib/behavior-handler";

export default class DScrollTrigger extends Component {
  @action
  handleClick(event) {
    const behavior = processBehavior({
      nativeEvent: event,
      defaultBehavior: { forceFocus: true, runAction: true },
      handler: this.args.onPress,
    });

    if (behavior.forceFocus) {
      event.currentTarget?.focus({ preventScroll: true });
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
