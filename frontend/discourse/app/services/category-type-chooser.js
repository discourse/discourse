import Service, { service } from "@ember/service";
import { emojiExists } from "pretty-text/emoji";
import { categoryTextColor } from "discourse/lib/category-type-utils";
import { isValidHex, normalizeHex } from "discourse/lib/color-transformations";
import { AUTO_GROUPS } from "discourse/lib/constants";
import { applyValueTransformer } from "discourse/lib/transformer";
import PermissionType from "discourse/models/permission-type";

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

  /** @type {Record<string, (number | null)[]>} */
  nameConflicts = {};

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
    const taken = this.nameConflicts[typeId]?.includes(parentId);
    return { ...defaults, name: taken ? "" : defaults.name };
  }

  permissionDefaultsFor(typeIds = []) {
    for (const id of typeIds) {
      const permissions = this.#defaults.get(id)?.permissions;
      if (permissions) {
        return { typeId: id, permissions };
      }
    }

    return {
      permissions: this.#groupPermissions({
        [AUTO_GROUPS.everyone.id]: PermissionType.FULL,
      }),
    };
  }

  reset() {
    this.nameConflicts = {};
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
      const defaults = {
        name: settings.name ?? type.name,
        style_type: useEmoji ? "emoji" : "icon",
        emoji: useEmoji ? emoji : null,
        icon: type.svg_icon ?? "square-full",
        color: backgroundColor,
        text_color: textColor,
      };
      if (settings.permissions) {
        defaults.permissions = this.#groupPermissions(settings.permissions);
      }
      this.#defaults.set(type.id, defaults);
    }
  }

  #groupPermissions(permissions) {
    return Object.entries(permissions).map(([groupId, permissionType]) => ({
      group_id: Number(groupId),
      group_name: this.site.groupsById[groupId].name,
      permission_type: permissionType,
    }));
  }
}
