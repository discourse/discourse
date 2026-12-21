import Component from "@glimmer/component";
import { cached } from "@glimmer/tracking";
import { Input } from "@ember/component";
import { action } from "@ember/object";
import { trackedArray } from "@ember/reactive/collections";
import {
  addUniqueValueToArray,
  removeValueFromArray,
  uniqueItemsFromArray,
} from "discourse/lib/array-tools";
import { makeArray } from "discourse/lib/helpers";
import { resettableTracked } from "discourse/lib/tracked-tools";
import { splitString } from "discourse/lib/utilities";
import ComboBox from "discourse/select-kit/components/combo-box";
import DReorderableList from "discourse/ui-kit/d-reorderable-list";

const INDEX_KEY = "@index";
const identity = (value) => value;

export default class ValueList extends Component {
  @resettableTracked choices = this.args.choices;

  /** @returns {string[]} */
  @cached
  get collection() {
    const { inputDelimiter, inputType, values } = this.args;
    if (inputType === "array") {
      return trackedArray(values);
    }
    return trackedArray(splitString(values, inputDelimiter || "\n"));
  }

  get noneKey() {
    return this.args.noneKey !== undefined
      ? this.args.noneKey
      : this.args.addKey;
  }

  get valueLabel() {
    return this.args.valueLabel ?? identity;
  }

  get filteredChoices() {
    return makeArray(this.choices).filter((i) => !this.collection.includes(i));
  }

  @action
  changeValue(index, event) {
    this.collection.splice(index, 1, event.target.value);
    this.#saveValues();
  }

  @action
  removeValue(value) {
    removeValueFromArray(this.collection, value);

    if (this.choices) {
      this.choices = uniqueItemsFromArray(this.choices.concat([value]));
    } else {
      this.choices = makeArray(value);
    }

    this.#saveValues();
  }

  @action
  selectChoice(choice) {
    addUniqueValueToArray(this.collection, choice);

    if (this.choices) {
      this.choices = this.choices.filter((item) => item.id !== choice);
    } else {
      this.choices = [];
    }

    this.#saveValues();
  }

  /**
   * Applies a committed move onto the collection and persists the new order.
   * Wrapping and announcements are the list's own.
   *
   * @param {import("discourse/ui-kit/d-reorderable-list/types").ReorderableMove<string>} move - The normalized move from the list.
   */
  @action
  handleMove(move) {
    this.collection.splice(0, this.collection.length, ...move.proposedToItems);
    this.#saveValues();
  }

  #saveValues() {
    this.args.onChange?.([...this.collection]);
  }

  <template>
    <div class="value-list" ...attributes>
      {{#if this.collection}}
        <DReorderableList
          class="values"
          @items={{this.collection}}
          @itemTag="div"
          @key={{INDEX_KEY}}
          @label={{this.valueLabel}}
          @onMove={{this.handleMove}}
          @onRemove={{this.removeValue}}
          @rowClass="value"
          @tag="div"
        >
          <:row as |value controls|>
            <Input
              class="value-input"
              title={{value}}
              @value={{value}}
              {{on "focusout" (fn this.changeValue controls.index)}}
            />
          </:row>
        </DReorderableList>
      {{/if}}

      <ComboBox
        @content={{this.filteredChoices}}
        @nameProperty={{null}}
        @onChange={{this.selectChoice}}
        @options={{hash allowAny=true none=this.noneKey disabled=@disabled}}
        @valueProperty={{null}}
      />
    </div>
  </template>
}
