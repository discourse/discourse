import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import DExpandingTextArea from "discourse/ui-kit/d-expanding-text-area";
import dConcatClass from "discourse/ui-kit/helpers/d-concat-class";
import dAutoFocus from "discourse/ui-kit/modifiers/d-auto-focus";

export default class CellEditor extends Component {
  @tracked isEditing = false;
  @tracked editValue = "";

  #initialValue;

  get columnType() {
    return this.args.column.type;
  }

  get isNull() {
    return this.args.value === null || this.args.value === undefined;
  }

  get isEmpty() {
    return this.args.value === "";
  }

  get isPlaceholder() {
    return this.isNull || this.isEmpty;
  }

  get displayValue() {
    if (this.isNull) {
      return "Null";
    }
    if (this.isEmpty) {
      return "Empty";
    }
    if (this.columnType === "date") {
      return this.formatDateValue(this.args.value);
    }
    return String(this.args.value);
  }

  @action
  startEditing() {
    if (this.columnType === "boolean") {
      return;
    }
    if (this.isNull) {
      this.editValue = "";
    } else if (this.columnType === "date") {
      this.editValue = this.formatDateValue(this.args.value);
    } else {
      this.editValue = String(this.args.value);
    }
    this.#initialValue = this.isNull ? null : this.editValue;
    this.isEditing = true;
  }

  @action
  handleKeydown(event) {
    if (event.isComposing) {
      return;
    }
    if (event.key === "Enter" && !event.shiftKey) {
      event.preventDefault();
      this.save();
    } else if (event.key === "Escape") {
      this.isEditing = false;
    }
  }

  @action
  save() {
    if (!this.isEditing) {
      return;
    }

    this.isEditing = false;

    if (this.editValue === this.#initialValue) {
      return;
    }

    this.args.onSave(this.args.column.name, this.editValue);
  }

  @action
  toggleBoolean() {
    const current = this.args.value;
    this.args.onSave(this.args.column.name, !current);
  }

  @action
  onInput(event) {
    this.editValue = event.target.value;
  }

  formatDateValue(value) {
    return String(value).slice(0, 10);
  }

  <template>
    <td
      class={{dConcatClass
        "workflows-data-table-viewer__cell"
        (if (eq this.columnType "boolean") "--boolean")
      }}
    >
      {{#if (eq this.columnType "boolean")}}
        <input
          checked={{@value}}
          class="workflows-data-table-viewer__checkbox"
          type="checkbox"
          {{on "change" this.toggleBoolean}}
        />
      {{else if (and this.isEditing (eq this.columnType "string"))}}
        <DExpandingTextArea
          aria-label={{@column.name}}
          class="workflows-data-table-viewer__cell-input"
          rows="1"
          @autoFocus={{true}}
          @input={{this.onInput}}
          @value={{this.editValue}}
          {{on "blur" this.save}}
          {{on "keydown" this.handleKeydown}}
        />
      {{else if this.isEditing}}
        <input
          class="workflows-data-table-viewer__cell-input"
          type={{this.columnType}}
          value={{this.editValue}}
          {{dAutoFocus}}
          {{on "blur" this.save}}
          {{on "keydown" this.handleKeydown}}
          {{on "input" this.onInput}}
        />
      {{else}}
        <button
          class={{dConcatClass
            "workflows-data-table-viewer__cell-value"
            (if this.isPlaceholder "is-null")
          }}
          type="button"
          {{on "click" this.startEditing}}
        >{{this.displayValue}}</button>
      {{/if}}
    </td>
  </template>
}
