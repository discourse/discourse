import { service } from "@ember/service";
import SelectLocaleEnum from "discourse/components/setting-field/-internals/select-locale-enum";
import EnumControl from "discourse/components/setting-field/enum";

export default class SettingFieldLocaleEnum extends EnumControl {
  @service languageNameLookup;

  SelectControl = SelectLocaleEnum;

  get rawChoices() {
    return super.rawChoices.map(({ value }) => ({
      value,
      name: this.languageNameLookup.getLanguageName(value),
    }));
  }
}
