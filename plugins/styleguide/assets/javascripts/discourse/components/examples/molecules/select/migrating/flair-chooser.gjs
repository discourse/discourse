import Component from "@glimmer/component";
import { service } from "@ember/service";
import FlairChooserControl from "discourse/select-kit/components/flair-chooser";
import DSelect from "discourse/ui-kit/select/d-select";
import { i18n } from "discourse-i18n";
import StyleguideSelectPair from "../../../../styleguide-select-pair.gjs";
import { comparisonControl, DemoSelection } from "./support.js";

const FlairChooser = comparisonControl(FlairChooserControl);

export default class FlairChooserPair extends Component {
  @service site;

  legacy = new DemoSelection(null);
  current = new DemoSelection(null);

  get flairs() {
    return this.site.groups.map((group) => ({
      id: group.id,
      name: group.name,
      flair_icon: group.flair_icon ?? "users",
      flair_bg_color: group.flair_bg_color,
      flair_color: group.flair_color,
    }));
  }

  <template>
    <StyleguideSelectPair
      @legacyName="FlairChooser"
      @legacyValue={{this.legacy.value}}
      @name="DSelect"
      @value={{this.current.value}}
    >
      <:legacy>
        <FlairChooser
          @content={{this.flairs}}
          @onChange={{this.legacy.update}}
          @options={{hash none="user.flair.none"}}
          @value={{this.legacy.value}}
        />
      </:legacy>
      <:current>
        <DSelect
          @clearMode="button"
          @onChange={{this.current.update}}
          @options={{this.flairs}}
          @texts={{hash placeholder=(i18n "user.flair.none")}}
          @value={{this.current.value}}
        />
      </:current>
    </StyleguideSelectPair>
  </template>
}
