import Component from "@glimmer/component";
import { action } from "@ember/object";
import { service } from "@ember/service";
import SimpleList from "discourse/admin/components/simple-list";
import { AUTOMATIC_MOBILE_FOOTER_TABS } from "discourse/lib/mobile-tab-bar";

export default class SettingFieldMobileFooterTabs extends Component {
  @service mobileTabBar;

  get values() {
    const value = this.args.field.value;
    return value === AUTOMATIC_MOBILE_FOOTER_TABS
      ? this.mobileTabBar.tabChoices.map(({ id }) => id).join("|")
      : value;
  }

  @action
  onChange(values) {
    this.args.field.set(values.join("|"));
  }

  <template>
    <@field.Control>
      <SimpleList
        @inputDelimiter="|"
        @namedChoices={{this.mobileTabBar.tabChoices}}
        @onChange={{this.onChange}}
        @values={{this.values}}
      />
    </@field.Control>
  </template>
}
