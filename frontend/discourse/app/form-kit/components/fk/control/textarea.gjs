import { cached } from "@glimmer/tracking";
import { action } from "@ember/object";
import { trustHTML } from "@ember/template";
import FKBaseControl from "discourse/form-kit/components/fk/control/base";
import { escapeExpression } from "discourse/lib/utilities";
import DExpandingTextArea from "discourse/ui-kit/d-expanding-text-area";
import dConcatClass from "discourse/ui-kit/helpers/d-concat-class";
import dElement from "discourse/ui-kit/helpers/d-element";
import dOnResize from "discourse/ui-kit/modifiers/d-on-resize";

export default class FKControlTextarea extends FKBaseControl {
  get style() {
    if (!this.args.height) {
      return;
    }

    return trustHTML(`height: ${escapeExpression(this.args.height)}px`);
  }

  get textareaElement() {
    return this.args.autoResize ? DExpandingTextArea : dElement("textarea");
  }

  @cached
  get _reportWidth() {
    const { onControlWidthChange } = this.args;
    let lastWidth;

    return (width) => {
      if (width !== lastWidth) {
        lastWidth = width;
        onControlWidthChange?.(width);
      }
    };
  }

  @action
  handleInput(event) {
    this.args.field.set(event.target.value);
  }

  @action
  handleResize([{ target }]) {
    this._reportWidth(target.offsetWidth);
  }

  /**
   * Handles keyboard shortcuts in the textarea.
   *
   * @param {KeyboardEvent} event - Keyboard event
   */
  @action
  onKeyDown(event) {
    // Ctrl/Cmd + Enter to submit
    if (
      (event.ctrlKey || event.metaKey) &&
      event.key === "Enter" &&
      !event.repeat
    ) {
      event.preventDefault();
      event.target.form?.dispatchEvent(
        new Event("submit", { bubbles: true, cancelable: true })
      );
    }
  }

  <template>
    <this.textareaElement
      aria-describedby={{@field.describedBy}}
      aria-invalid={{if @field.error "true"}}
      class={{dConcatClass
        "form-kit__control-textarea"
        (if @noResize "--no-resize")
      }}
      disabled={{@field.disabled}}
      id={{@field.id}}
      name={{@field.name}}
      style={{this.style}}
      value={{@field.value}}
      ...attributes
      {{on "input" this.handleInput}}
      {{on "keydown" this.onKeyDown}}
      {{(if @onControlWidthChange (modifier dOnResize this.handleResize))}}
    />
  </template>
}
