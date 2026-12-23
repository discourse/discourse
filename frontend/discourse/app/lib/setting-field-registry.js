import BoolControl from "discourse/components/setting-field/bool";
import CategoryControl from "discourse/components/setting-field/category";
import CategoryListControl from "discourse/components/setting-field/category-list";
import CheckboxGroupControl from "discourse/components/setting-field/checkbox-group";
import ColorControl from "discourse/components/setting-field/color";
import CompactListControl from "discourse/components/setting-field/compact-list";
import DatetimeControl from "discourse/components/setting-field/datetime";
import DecimalControl from "discourse/components/setting-field/decimal";
import DurationControl from "discourse/components/setting-field/duration";
import EnumControl from "discourse/components/setting-field/enum";
import FontListControl from "discourse/components/setting-field/font-list";
import GroupControl from "discourse/components/setting-field/group";
import GroupListControl from "discourse/components/setting-field/group-list";
import HostListControl from "discourse/components/setting-field/host-list";
import IconControl from "discourse/components/setting-field/icon";
import IntegerControl from "discourse/components/setting-field/integer";
import LocaleEnumControl from "discourse/components/setting-field/locale-enum";
import LocaleListControl from "discourse/components/setting-field/locale-list";
import RadioGroupControl from "discourse/components/setting-field/radio-group";
import TagGroupListControl from "discourse/components/setting-field/tag-group-list";
import TagListControl from "discourse/components/setting-field/tag-list";
import TopicControl from "discourse/components/setting-field/topic";

const REGISTRY = {};

export const CUSTOM_CONTROL = { type: "custom" };

export function registerSettingFieldType(type, entry) {
  REGISTRY[type] = entry;
}

export function resolveSettingFieldType(definition) {
  return REGISTRY[typeKeyFor(definition)];
}

export function settingFieldValidation(definition) {
  const rules = [];

  if (definition.required) {
    rules.push("required");
  }

  if (definition.type === "integer") {
    rules.push("number");
  }

  return rules.length > 0 ? rules.join("|") : undefined;
}

function typeKeyFor({ type, subtype, list_type }) {
  if (subtype && REGISTRY[subtype]) {
    return subtype;
  }

  let resolved = type;
  if (type === "list" && list_type) {
    resolved = `${list_type}_list`;
  }

  if (resolved && REGISTRY[resolved]) {
    return resolved;
  }

  return "default";
}

registerSettingFieldType("default", { type: "input" });
registerSettingFieldType("textarea", {
  type: "textarea",
});
registerSettingFieldType("email", {
  type: "input-email",
});
registerSettingFieldType("date", { type: "input-date" });
registerSettingFieldType("password", {
  type: "password",
});
registerSettingFieldType("radio-group", {
  type: "radio-group",
  renderer: RadioGroupControl,
});
registerSettingFieldType("checkbox-group", {
  type: "custom",
  renderer: CheckboxGroupControl,
});
// TODO (select-kit-replacement-cleanup): make `custom` the type and drop `newSelectControlsType`.
registerSettingFieldType("enum", {
  type: "select",
  newSelectControlsType: "custom",
  renderer: EnumControl,
});
registerSettingFieldType("locale_enum", {
  type: "select",
  newSelectControlsType: "custom",
  renderer: LocaleEnumControl,
});
registerSettingFieldType("icon", {
  type: "icon",
  renderer: IconControl,
});
registerSettingFieldType("color", {
  type: "color",
  renderer: ColorControl,
});
registerSettingFieldType("category", {
  ...CUSTOM_CONTROL,
  renderer: CategoryControl,
});
registerSettingFieldType("group", {
  ...CUSTOM_CONTROL,
  renderer: GroupControl,
});
registerSettingFieldType("tag_list", {
  ...CUSTOM_CONTROL,
  renderer: TagListControl,
});
registerSettingFieldType("tag_group_list", {
  ...CUSTOM_CONTROL,
  renderer: TagGroupListControl,
});
registerSettingFieldType("group_list", {
  ...CUSTOM_CONTROL,
  renderer: GroupListControl,
});
registerSettingFieldType("category_list", {
  ...CUSTOM_CONTROL,
  renderer: CategoryListControl,
});
registerSettingFieldType("compact_list", {
  ...CUSTOM_CONTROL,
  renderer: CompactListControl,
});
registerSettingFieldType("host_list", {
  ...CUSTOM_CONTROL,
  renderer: HostListControl,
});
registerSettingFieldType("font_list", {
  ...CUSTOM_CONTROL,
  renderer: FontListControl,
});
registerSettingFieldType("locale_list", {
  ...CUSTOM_CONTROL,
  renderer: LocaleListControl,
});
registerSettingFieldType("topic", {
  ...CUSTOM_CONTROL,
  renderer: TopicControl,
});
registerSettingFieldType("datetime", {
  ...CUSTOM_CONTROL,
  renderer: DatetimeControl,
});
registerSettingFieldType("bool", {
  type: "checkbox",
  includeDescription: false,
  renderer: BoolControl,
});
registerSettingFieldType("decimal", {
  type: "input-number",
  renderer: DecimalControl,
});
registerSettingFieldType("integer", {
  type: "input-number",
  renderer: IntegerControl,
});
registerSettingFieldType("duration", {
  type: "custom",
  renderer: DurationControl,
});
