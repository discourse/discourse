import IpAddressList from "discourse/admin/components/ip-address-list";
import CompactListControl from "discourse/components/setting-field/compact-list";

export default class SettingFieldIpAddressList extends CompactListControl {
  <template>
    <@field.Control>
      <IpAddressList
        @disabled={{@field.disabled}}
        @id={{@field.id}}
        @onChange={{this.onChange}}
        @showInlineError={{false}}
        @value={{this.settingValue}}
      />
    </@field.Control>
  </template>
}
