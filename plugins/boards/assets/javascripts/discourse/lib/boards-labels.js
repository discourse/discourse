import { trustHTML } from "@ember/template";
import { isValidHex, normalizeHex } from "discourse/lib/color-transformations";

export function labelText(label) {
  return label.text || label.tag_name;
}

export function labelColorStyle(color) {
  if (isValidHex(color)) {
    return trustHTML(`--discourse-boards-label-color: #${normalizeHex(color)}`);
  }
}
