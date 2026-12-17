import Component from "@glimmer/component";
import { action } from "@ember/object";
import ColorList from "discourse/admin/components/color-list";

const TOKEN_SEPARATOR = "|";

export default class SettingFieldColorList extends Component {
  @action
  onChange(colors) {
    this.args.field.set(colors.join(TOKEN_SEPARATOR));
  }

  <template>
    <@field.Control>
      <ColorList
        @disabled={{@field.disabled}}
        @onChange={{this.onChange}}
        @values={{@field.value}}
      />
    </@field.Control>
  </template>
}
