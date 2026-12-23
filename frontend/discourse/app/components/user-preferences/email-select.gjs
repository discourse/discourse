import Component from "@glimmer/component";
import { action } from "@ember/object";

export default class EmailSelect extends Component {
  @action
  setValue(selected, { name, set }) {
    const option = this.args.options.find(
      ({ value }) => String(value) === selected
    );
    return set(name, option.value);
  }

  <template>
    <@form.Field
      @description={{@description}}
      @disabled={{@disabled}}
      @format="full"
      @name={{@name}}
      @onSet={{this.setValue}}
      @title={{@title}}
      @type="select"
      @validation="required"
      as |field|
    >
      <field.Control as |select|>
        {{#each @options as |option|}}
          <select.Option @value={{option.value}}>{{option.name}}</select.Option>
        {{/each}}
      </field.Control>
    </@form.Field>
  </template>
}
