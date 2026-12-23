import Component from "@glimmer/component";
import EmailGroupUserChooserControl from "discourse/select-kit/components/email-group-user-chooser";
import DSelectUser from "discourse/ui-kit/select/recipes/users/d-select-user";
import StyleguideSelectPair from "../../../../styleguide-select-pair.gjs";
import { comparisonControl, DemoSelection } from "./support.js";

const EmailGroupUserChooser = comparisonControl(EmailGroupUserChooserControl);

export default class EmailGroupUserChooserPair extends Component {
  legacy = new DemoSelection([]);
  current = new DemoSelection([]);

  <template>
    <StyleguideSelectPair
      @legacyName="EmailGroupUserChooser"
      @legacyValue={{this.legacy.value}}
      @name="DSelectUser"
      @value={{this.current.value}}
    >
      <:legacy>
        <EmailGroupUserChooser
          @onChange={{this.legacy.update}}
          @options={{hash allowEmails=true includeMessageableGroups=true}}
          @value={{this.legacy.value}}
        />
      </:legacy>
      <:current>
        <DSelectUser
          @emails={{true}}
          @includeGroups="messageable"
          @multiple={{true}}
          @onChange={{this.current.update}}
          @value={{this.current.value}}
        />
      </:current>
    </StyleguideSelectPair>
  </template>
}
