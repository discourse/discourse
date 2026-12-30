import Component from "@glimmer/component";
import { service } from "@ember/service";
import GroupChooserControl from "discourse/select-kit/components/group-chooser";
import DSelectGroup from "discourse/ui-kit/select/recipes/groups/d-select-group";
import StyleguideSelectPair from "../../../../styleguide-select-pair.gjs";
import { comparisonControl, DemoSelection } from "./support.js";

const GroupChooser = comparisonControl(GroupChooserControl);

export default class GroupChooserPair extends Component {
  @service site;

  legacy = new DemoSelection([]);
  current = new DemoSelection([]);

  <template>
    <StyleguideSelectPair
      @legacyName="GroupChooser"
      @legacyValue={{this.legacy.value}}
      @name="DSelectGroup"
      @value={{this.current.value}}
    >
      <:legacy>
        <GroupChooser
          @content={{this.site.groups}}
          @onChange={{this.legacy.update}}
          @value={{this.legacy.value}}
        />
      </:legacy>
      <:current>
        <DSelectGroup
          @multiple={{true}}
          @onChange={{this.current.update}}
          @value={{this.current.value}}
        />
      </:current>
    </StyleguideSelectPair>
  </template>
}
