import type { DSelectSignature } from "discourse/ui-kit/select/d-select";

/**
 * The select arguments every recipe accepts and forwards to its select unchanged. A list recipe,
 * which has no popup, leaves out `contentClass`.
 */
export const RECIPE_ARGS = [
  "contentClass",
  "identifier",
  "instanceContext",
  "selectedIcon",
] as const;

/** The select arguments every recipe that can hold several values also forwards. */
export const MULTI_RECIPE_ARGS = [...RECIPE_ARGS, "lockedValues"] as const;

/**
 * The select arguments a FormKit select field passes to its recipe, so the field names,
 * describes and validates it. A recipe that can't hold none forwards all but `noneOption` and
 * `clearMode`; a recipe that holds one value ignores `multiple`, `maximum` and `minimum`.
 */
export const FORM_FIELD_ARGS = [
  "ariaLabelledBy",
  "ariaRequired",
  "clearMode",
  "describedBy",
  "disabled",
  "id",
  "invalid",
  "maximum",
  "minimum",
  "multiple",
  "noneOption",
] as const;

/** The arguments of {@link RECIPE_ARGS}, for a recipe signature to extend. */
export type SelectRecipeArgs = Pick<
  DSelectSignature["Args"],
  (typeof RECIPE_ARGS)[number]
>;

/** The names in {@link MULTI_RECIPE_ARGS}, for a recipe that picks its select arguments. */
export type MultiSelectRecipeArg = (typeof MULTI_RECIPE_ARGS)[number];

/** The arguments of {@link MULTI_RECIPE_ARGS}, for a multi-value recipe signature to extend. */
export type MultiSelectRecipeArgs = Pick<
  DSelectSignature["Args"],
  MultiSelectRecipeArg
>;
