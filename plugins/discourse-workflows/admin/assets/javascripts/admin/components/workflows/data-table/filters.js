import { i18n } from "discourse-i18n";
import { localeKeyPart } from "../../../lib/workflows/property-engine.js";

const FILTER_EDITOR_I18N = "discourse_workflows.data_tables.filter_editor";

const NULL_CHECKS = ["empty", "notEmpty"];
const DATE_COMPARISONS = ["on", "before", "after"];
const EQUALITY = ["equals", "notEquals"];

export const OPERATORS_BY_TYPE = {
  string: ["contains", "notContains", ...EQUALITY, ...NULL_CHECKS],
  number: [...EQUALITY, "gt", "gte", "lt", "lte", ...NULL_CHECKS],
  boolean: ["true", "false", ...NULL_CHECKS],
  date: [...DATE_COMPARISONS, ...NULL_CHECKS],
};

const API_CONDITIONS = {
  equals: "eq",
  notEquals: "neq",
  contains: "ilike",
  notContains: "not_ilike",
  empty: "eq",
  notEmpty: "neq",
  true: "eq",
  false: "eq",
};

export function operatorOptionsForColumnType(type) {
  return OPERATORS_BY_TYPE[type].map((id) => {
    const scope =
      NULL_CHECKS.includes(id) || DATE_COMPARISONS.includes(id)
        ? FILTER_EDITOR_I18N
        : "discourse_workflows.if";
    return { id, name: i18n(`${scope}.operators.${localeKeyPart(id)}`) };
  });
}

export function filterLabel({ columnName, operator, value }) {
  return i18n(`${FILTER_EDITOR_I18N}.chip.${localeKeyPart(operator)}`, {
    column: columnName,
    value,
  });
}

function filterConditions({ columnName, operator, value }) {
  if (!DATE_COMPARISONS.includes(operator)) {
    return [
      { columnName, condition: API_CONDITIONS[operator] ?? operator, value },
    ];
  }

  // Match whole UTC days, including fractional seconds before the next midnight.
  const start = `${value}T00:00:00Z`;
  const next = new Date(start);
  next.setUTCDate(next.getUTCDate() + 1);
  const end = next.toISOString();
  if (operator === "before") {
    return [{ columnName, condition: "lt", value: start }];
  }
  if (operator === "after") {
    return [{ columnName, condition: "gte", value: end }];
  }
  return [
    { columnName, condition: "gte", value: start },
    { columnName, condition: "lt", value: end },
  ];
}

export function queryString({ filters, sort }, offset) {
  const params = new URLSearchParams();
  if (offset) {
    params.set("offset", offset);
  }
  if (sort) {
    params.set("sort_by", sort.columnName);
    params.set("sort_direction", sort.direction);
  }
  if (filters.length) {
    params.set("filter[type]", "and");
    // Rails groups repeated [] keys into conditions. Omit null values to
    // distinguish them from empty strings.
    for (const { columnName, condition, value } of filters.flatMap(
      filterConditions
    )) {
      params.append("filter[filters][][columnName]", columnName);
      params.append("filter[filters][][condition]", condition);
      if (value != null) {
        params.append("filter[filters][][value]", value);
      }
    }
  }
  return params.size ? `?${params}` : "";
}
