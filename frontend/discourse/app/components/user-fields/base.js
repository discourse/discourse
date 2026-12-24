/* eslint-disable ember/no-classic-components, ember/require-tagless-components */
import Component from "@ember/component";
import { computed } from "@ember/object";
import { classNameBindings } from "@ember-decorators/component";
import { makeArray } from "discourse/lib/helpers";
import { selectControl } from "discourse/lib/select-control";

/** An answer is its option's text, so the text is both the id and the name. */
function answerRecord(answer) {
  return { id: answer, name: answer };
}

@classNameBindings(":user-field", "field.field_type", "customFieldClass")
export default class UserFieldBase extends Component {
  /** Names an answer the field no longer offers by its text. */
  createUnresolvedRecord = answerRecord;

  @computed
  get noneLabel() {
    return "user_fields.none";
  }

  /** A missing required field starts as blank text, which is no answer. */
  @computed("value")
  get answer() {
    return this.value || null;
  }

  @computed("field.options.[]")
  get optionRecords() {
    return makeArray(this.field?.options).map(answerRecord);
  }

  @computed("field.name")
  get customFieldClass() {
    if (this.field?.name) {
      const fieldName = this.field.name
        .replace(/\s+/g, "-")
        .replace(/[!\"#$%&'\(\)\*\+,\.\/:;<=>\?\@\[\\\]\^`\{\|\}~]/g, "")
        .toLowerCase();
      return fieldName && `user-field-${fieldName}`;
    }
  }

  didInsertElement() {
    super.didInsertElement(...arguments);

    const hasSelect =
      this.element.matches(".user-field.dropdown") ||
      this.element.querySelector(".d-select");
    let element = hasSelect ? selectControl(this.element) : null;
    element = element || this.element.querySelector("input");
    this.field.element = element;
  }
}
