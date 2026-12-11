import { i18n } from "discourse-i18n";

function matchesType(item, type) {
  if (type === "integer") {
    return Number.isInteger(item);
  }
  if (type === "array") {
    return Array.isArray(item);
  }
  if (type === "null") {
    return item === null;
  }
  if (type === "object") {
    return item !== null && typeof item === "object" && !Array.isArray(item);
  }
  return typeof item === type;
}

export function parseParameterValue(value, type, itemType) {
  switch (type) {
    case "integer":
      if (!String(value).trim() || !Number.isInteger(Number(value))) {
        throw new Error(
          i18n("discourse_ai.tools.test_modal.invalid_integer", { value })
        );
      }
      return Number(value);
    case "number":
      if (!String(value).trim() || !Number.isFinite(Number(value))) {
        throw new Error(
          i18n("discourse_ai.tools.test_modal.invalid_number", { value })
        );
      }
      return Number(value);
    case "boolean": {
      const normalized = String(value).toLowerCase();
      if (normalized !== "true" && normalized !== "false") {
        throw new Error(
          i18n("discourse_ai.tools.test_modal.invalid_boolean", { value })
        );
      }
      return normalized === "true";
    }
    case "array": {
      let parsed;
      try {
        parsed = JSON.parse(value);
      } catch {
        // Report an example in the form instead of the parser error.
      }

      if (!Array.isArray(parsed)) {
        throw new Error(i18n("discourse_ai.tools.test_modal.invalid_array"));
      }
      if (itemType && parsed.some((item) => !matchesType(item, itemType))) {
        throw new Error(
          i18n("discourse_ai.tools.test_modal.invalid_array_item_type", {
            type: itemType,
          })
        );
      }
      return parsed;
    }
    default:
      return value;
  }
}

export function formatParameterChoice(value) {
  return Array.isArray(value) ? JSON.stringify(value) : String(value);
}
