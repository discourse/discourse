import Service, { service } from "@ember/service";
import { emojiExists } from "pretty-text/emoji";
import { categoryTextColor } from "discourse/lib/category-type-utils";
import { isValidHex, normalizeHex } from "discourse/lib/color-transformations";
import { applyValueTransformer } from "discourse/lib/transformer";

function unusedColor(palette, used) {
  const preset = palette.find((color) => !used.has(color));
  if (preset) {
    return preset;
  }

  let color;
  do {
    color = Math.floor(Math.random() * 0x1000000)
      .toString(16)
      .padStart(6, "0")
      .toUpperCase();
  } while (used.has(color));
  return color;
}

/**
 * @typedef {{
 *   id: string,
 *   name: string,
 *   title: string,
 *   description: string,
 *   icon: string,
 *   svg_icon?: string | null,
 *   available: boolean,
 *   visible: boolean,
 *   configuration_schema: Record<string, Record<string, unknown>[]>,
 *   required_plugin?: string,
 *   can_enable_plugin?: boolean,
 *   contact_admin_username?: string,
 *   [key: string]: unknown,
 * }} CategoryType
 */

export default class CategoryTypeChooser extends Service {
  @service router;
  @service site;
  @service siteSettings;

  /** @type {CategoryType[]} */
  allTypes = [];

  /** @type {[string, number | null][]} */
  nameConflicts = [];

  #defaults = new Map();

  /** @type {{ type: CategoryType, count: number } | null} */
  #selection = null;

  get hasCompletedSetup() {
    return this.#selection !== null;
  }

  get currentSelection() {
    return this.#selection;
  }

  choose(type, count, accents = new Map()) {
    this.#selection = { type, count };
    this.#assignDefaults(accents);
  }

  defaultsFor(typeId, parentId = null) {
    const defaults = this.#defaults.get(typeId);
    const lowerName = defaults.name.toLowerCase();
    const taken =
      this.nameConflicts.some(
        ([name, id]) => id === parentId && name.toLowerCase() === lowerName
      ) ||
      this.site.categories.some(
        (category) =>
          (category.parent_category_id ?? null) === parentId &&
          category.nameLower === lowerName
      );
    return { ...defaults, name: taken ? "" : defaults.name };
  }

  reset() {
    this.nameConflicts = [];
    this.#defaults.clear();
    this.#selection = null;
  }

  createCategory() {
    this.router.transitionTo("newCategory.setup");
  }

  #assignDefaults(accents) {
    const used = new Set(accents.values());
    for (const { color } of this.site.categories) {
      if (color) {
        used.add(normalizeHex(color).toUpperCase());
      }
    }
    const palette = this.siteSettings.category_colors
      .split("|")
      .filter(isValidHex)
      .map((color) => normalizeHex(color).toUpperCase());
    const assigned = new Set();

    for (const type of this.allTypes) {
      const settings = Object.fromEntries(
        (type.configuration_schema.general_category_settings ?? []).map(
          (setting) => [setting.key, setting.default]
        )
      );
      const emoji = type.icon || settings.emoji;
      const useEmoji =
        !type.svg_icon &&
        this.siteSettings.enable_emoji &&
        emoji &&
        emojiExists(emoji);
      let color = accents.get(type.id);
      if (!color || assigned.has(color)) {
        color = unusedColor(palette, used);
      }
      assigned.add(color);
      used.add(color);
      const { backgroundColor, textColor } = applyValueTransformer(
        "category-default-colors",
        { backgroundColor: color, textColor: categoryTextColor(color) }
      );
      this.#defaults.set(type.id, {
        name: settings.name ?? type.name,
        style_type: useEmoji ? "emoji" : "icon",
        emoji: useEmoji ? emoji : null,
        icon: type.svg_icon ?? "square-full",
        color: backgroundColor,
        text_color: textColor,
      });
    }
  }
}
