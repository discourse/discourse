import Component from "@glimmer/component";
import { service } from "@ember/service";
import GroupDropdownControl from "discourse/select-kit/components/group-dropdown";
import DSelectGroup from "discourse/ui-kit/select/recipes/groups/d-select-group";
import StyleguideSelectPair from "../../../../styleguide-select-pair.gjs";
import { comparisonControl, DemoSelection } from "./support.js";

const GroupDropdown = comparisonControl(GroupDropdownControl);

export default class GroupDropdownPair extends Component {
  @service site;

  legacy = new DemoSelection(null);
  current = new DemoSelection(null);

  get groupNames() {
    return this.site.groups.map((group) => group.name);
  }

  <template>
    <StyleguideSelectPair
      @legacyName="GroupDropdown"
      @legacyValue={{this.legacy.value}}
      @name="DSelectGroup"
      @value={{this.current.value}}
    >
      <:legacy>
        <GroupDropdown
          @groups={{this.groupNames}}
          @onChange={{this.legacy.update}}
          @value={{this.legacy.value}}
        />
      </:legacy>
      <:current>
        <DSelectGroup
          @caretIcon={{hash open="angle-down" closed="angle-right"}}
          @emit="names"
          @onChange={{this.current.update}}
          @value={{this.current.value}}
          @variant="button"
        />
      </:current>
    </StyleguideSelectPair>
  </template>
}
