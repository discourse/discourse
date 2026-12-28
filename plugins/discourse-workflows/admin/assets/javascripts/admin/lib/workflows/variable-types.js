import { isEmpty } from "@ember/utils";
import SiteSetting from "discourse/admin/models/site-setting";
import { i18n } from "discourse-i18n";

export const WORKFLOW_VARIABLE_TYPE_VALUES = [
  "string",
  "integer",
  "boolean",
  "enum",
  "category",
  "category_list",
  "group",
  "group_list",
  "tag_list",
  "simple_list",
];

export function workflowVariableTypeLabel(variableType) {
  return i18n(`discourse_workflows.workflow_variables.types.${variableType}`);
}

const SITE_SETTING_TYPES = {
  string: { type: "string" },
  integer: { type: "integer" },
  boolean: { type: "bool" },
  enum: { type: "enum" },
  category: { type: "category" },
  category_list: { type: "list", list_type: "category" },
  group: { type: "group" },
  group_list: { type: "list", list_type: "group" },
  tag_list: { type: "list", list_type: "tag" },
  simple_list: { type: "simple_list" },
};

/**
 * A site setting definition for a variable's value, so the value can use
 * the same typed control as a site setting of that type.
 */
export function workflowVariableValueDefinition(variableType, choices = []) {
  const { type, list_type } =
    SITE_SETTING_TYPES[variableType] ?? SITE_SETTING_TYPES.string;

  return {
    ...SiteSetting.create({
      setting: "value",
      type,
      list_type,
      valid_values: choices,
      value: "",
      default: "",
    }).definition,
    label: i18n("discourse_workflows.variables.value"),
    description: undefined,
  };
}

// Values are stored as strings; booleans and integers use typed form values.
export function workflowVariableFormValue(variableType, value) {
  if (variableType === "boolean") {
    return value === "true";
  }

  if (variableType === "integer") {
    return isEmpty(value) ? null : parseInt(value, 10);
  }

  return value ?? "";
}

export function workflowVariableWireValue(variableType, value) {
  if (variableType === "boolean") {
    return value ? "true" : "false";
  }

  if (variableType === "integer") {
    return isEmpty(value) ? "" : String(Math.trunc(value));
  }

  return isEmpty(value) ? "" : String(value);
}
