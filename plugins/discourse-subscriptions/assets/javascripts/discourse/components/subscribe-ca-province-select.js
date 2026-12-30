import { computed } from "@ember/object";
import { classNames } from "@ember-decorators/component";
import ComboBoxComponent from "discourse/select-kit/components/combo-box";
import {
  pluginApiIdentifiers,
  selectKitOptions,
} from "discourse/select-kit/components/select-kit";
import { i18n } from "discourse-i18n";
import { caProvinceOptions } from "../lib/address-options.js";

@selectKitOptions({
  filterable: true,
  allowAny: false,
  translatedNone: i18n(
    "discourse_subscriptions.subscribe.cardholder_address.province"
  ),
})
@pluginApiIdentifiers("subscribe-ca-province-select")
@classNames("subscribe-address-state-select")
export default class SubscribeCaProvinceSelect extends ComboBoxComponent {
  nameProperty = "name";
  valueProperty = "value";

  @computed
  get content() {
    return caProvinceOptions();
  }
}
