import { action } from "@ember/object";
import { trustHTML } from "@ember/template";
import CodeEditor from "discourse/components/code-editor";
import FKBaseControl from "discourse/form-kit/components/fk/control/base";
import { escapeExpression } from "discourse/lib/utilities";

export default class FKControlCode extends FKBaseControl {
  get style() {
    if (!this.args.height) {
      return;
    }

    return trustHTML(`height: ${escapeExpression(this.args.height)}px`);
  }

  @action
  handleInput(content) {
    this.args.field.set(content);
  }

  <template>
    <CodeEditor
      class="form-kit__control-code"
      name={{@field.name}}
      style={{this.style}}
      ...attributes
      @ariaLabel={{unless @field.showTitle @field.title}}
      @describedBy={{@field.describedBy}}
      @disabled={{@field.disabled}}
      @inputId={{@field.id}}
      @invalid={{if @field.error true}}
      @labelledBy={{if @field.showTitle @field.labelId}}
      @language={{@lang}}
      @onChange={{this.handleInput}}
      @resizable={{true}}
      @value={{@field.value}}
    />
  </template>
}
