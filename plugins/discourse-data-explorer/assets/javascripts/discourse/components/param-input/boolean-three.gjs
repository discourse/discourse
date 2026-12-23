import Component from "@glimmer/component";
import { i18n } from "discourse-i18n";

export default class BooleanThree extends Component {
  get options() {
    return [
      { id: "Y", name: i18n("explorer.types.bool.true") },
      { id: "N", name: i18n("explorer.types.bool.false") },
      { id: "#null", name: i18n("explorer.types.bool.null_") },
    ];
  }

  <template>
    <@Control
      name={{@info.identifier}}
      @options={{this.options}}
      @variant="static"
    />
  </template>
}
