import IpAddressList from "discourse/admin/components/ip-address-list";
import { splitIpSettingEntries } from "discourse/admin/lib/ip-address-list";
import CompactListControl from "discourse/components/setting-field/compact-list";

export default class SettingFieldIpAddressList extends CompactListControl {
  get settingValue() {
    return splitIpSettingEntries(this.args.field.value);
  }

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
