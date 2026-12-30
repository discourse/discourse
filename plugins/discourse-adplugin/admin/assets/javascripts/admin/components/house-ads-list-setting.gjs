import { action } from "@ember/object";
import { service } from "@ember/service";
import { makeArray } from "discourse/lib/helpers";
import DButton from "discourse/ui-kit/d-button";
import DSelect from "discourse/ui-kit/select/d-select";
import HouseAdsChooser from "./house-ads-chooser.js";
import HouseAdsSetting from "./house-ads-setting.gjs";

export default class HouseAdsListSetting extends HouseAdsSetting {
  @service siteSettings;

  labelId = `house-ads-${this.args.name}-label`;

  get adNames() {
    return this.args.allAds?.map?.((item) => item.name) ?? [];
  }

  get adOptions() {
    return this.adNames.map((name) => ({ id: name, name }));
  }

  get heldAdNames() {
    return (this.adValue ?? "").split("|").filter(Boolean);
  }

  @action
  changeAdValue(value) {
    this.adValue = makeArray(value).join("|");
  }

  <template>
    <div class="house-ads-setting house-ads-list-setting" ...attributes>
      <label for={{@name}} id={{this.labelId}}>{{this.title}}</label>
      {{! TODO (select-kit-replacement-cleanup): Remove the legacy branch after rollout. }}
      {{#if this.siteSettings.enable_new_select_controls}}
        <DSelect
          class="house-ads-chooser"
          @ariaLabelledBy={{this.labelId}}
          @multiple={{true}}
          @onChange={{this.changeAdValue}}
          @options={{this.adOptions}}
          @value={{this.heldAdNames}}
        />
      {{else}}
        <HouseAdsChooser
          @choices={{this.adNames}}
          @onChange={{this.changeAdValue}}
          @settingValue={{this.adValue}}
        />
      {{/if}}
      <div class="setting-controls">
        {{#if this.changed}}
          <DButton class="ok" @action={{this.save}} @icon="check" />
          <DButton class="cancel" @action={{this.cancel}} @icon="xmark" />
        {{/if}}
      </div>
      <p class="help">{{this.help}}</p>
    </div>
  </template>
}
