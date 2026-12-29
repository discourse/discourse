import { isDocumentRTL } from "discourse/lib/text-direction";

export const TRANSFORM_PROPS = new Set([
  "translate",
  "translateX",
  "translateY",
  "translateZ",
  "scale",
  "scaleX",
  "scaleY",
  "scaleZ",
  "rotate",
  "rotateX",
  "rotateY",
  "rotateZ",
  "skew",
  "skewX",
  "skewY",
]);

export function toKebabCase(property: string) {
  if (property.startsWith("--")) {
    return property;
  }

  const prefix =
    property.startsWith("webkit") || property.startsWith("moz") ? "-" : "";
  return prefix + property.replace(/[A-Z]/g, "-$&").toLowerCase();
}

/** Convert between a sheet's logical axis and the browser's signed x coordinates. */
export function horizontalOffset(value: number) {
  return isDocumentRTL() ? -value : value;
}
