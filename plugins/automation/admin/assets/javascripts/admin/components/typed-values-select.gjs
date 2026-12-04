import Component from "@glimmer/component";
import DSelect from "discourse/ui-kit/select/d-select";

/** A value as the select's record. */
function valueRecord(value) {
  const name = value.trim();
  return { id: name, name };
}

/** Holds several values, picked from `@options` or typed. */
export default class TypedValuesSelect extends Component {
  get options() {
    return [
      ...new Set([...(this.args.options ?? []), ...(this.args.value || [])]),
    ].map(valueRecord);
  }

  <template>
    <DSelect
      @allowCreate={{true}}
      @createOption={{valueRecord}}
      @disabled={{@disabled}}
      @multiple={{true}}
      @onChange={{@onChange}}
      @options={{this.options}}
      @texts={{@texts}}
      @value={{@value}}
    />
  </template>
}
