import Component from "@glimmer/component";
import UserChooserControl from "discourse/select-kit/components/user-chooser";
import DSelectUser from "discourse/ui-kit/select/recipes/users/d-select-user";
import StyleguideSelectPair from "../../../../styleguide-select-pair.gjs";
import { comparisonControl, DemoSelection } from "./support.js";

const UserChooser = comparisonControl(UserChooserControl);

export default class UserChooserPair extends Component {
  legacy = new DemoSelection([]);
  current = new DemoSelection([]);

  <template>
    <StyleguideSelectPair
      @legacyName="UserChooser"
      @legacyValue={{this.legacy.value}}
      @name="DSelectUser"
      @value={{this.current.value}}
    >
      <:legacy>
        <UserChooser
          @onChange={{this.legacy.update}}
          @options={{hash excludeCurrentUser=true}}
          @value={{this.legacy.value}}
        />
      </:legacy>
      <:current>
        <DSelectUser
          @excludeCurrentUser={{true}}
          @multiple={{true}}
          @onChange={{this.current.update}}
          @value={{this.current.value}}
        />
      </:current>
    </StyleguideSelectPair>
  </template>
}
