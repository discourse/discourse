import { getOwner } from "@ember/owner";
import { schedule } from "@ember/runloop";
import type { CustomizationSource } from "discourse/lib/customization-source";
import deprecated from "discourse/lib/deprecated";
import {
  type default as identifySource,
  noticeSourceFor,
} from "discourse/lib/source-identifier";
import compatModules from "discourse/select-kit/compat-modules";

/** The Meta topic that explains how to move themes and plugins to the new select controls. */
export const SELECT_CONTROLS_UPGRADE_URL =
  "https://meta.discourse.org/t/-/420984";

/** The deprecation id. The workflow throws on it in development. */
const SELECT_KIT_MODIFY_CLASS_DEPRECATION_ID =
  "discourse.legacy-select.modify-class";

/** The deprecation id for `api.modifySelectKit` registrations. */
const MODIFY_SELECT_KIT_DEPRECATION_ID =
  "discourse.legacy-select.modify-select-kit";

/**
 * Select-kit modules, by path relative to `select-kit/components` (`"category-drop"`,
 * `"select-kit/select-kit-row"`), whose core call sites render the new select controls when
 * `enable_new_select_controls` is on. A family adds its modules here when its converted call
 * sites merge; a patch on any other module still reaches every call site, so it isn't reported.
 * Renders match subclasses too, so list a module only when core renders none of its subclasses.
 */
export const MIGRATED_SELECT_KIT_MODULES = new Set<string>([
  "category-chooser",
  "category-drop",
  "category-drop/category-drop-header",
  "category-drop-more-collection",
  "category-row",
  "category-selector",
  "multiple-categories-selector",
  "search-advanced-category-chooser",
  "selected-choice-category",

  "mini-tag-chooser",
  "mini-tag-chooser/selected-collection",
  "tag-chooser",
  "tag-chooser-row",
  "tag-drop",
  "tag-drop/tag-drop-header",
  "tag-dropdown",
  "tag-group-chooser",
  "tag-row",
  "tags-intersection-chooser",

  "email-group-user-chooser",
  "email-group-user-chooser-filter",
  "email-group-user-chooser-row",
  "group-chooser",
  "user-chooser",
  "user-chooser/user-row",

  "topic-chooser",
  "topic-row",
]);

const selectKitModules = compatModules as Record<
  string,
  { default?: unknown } | undefined
>;

let legacyRenderNotices = new WeakSet<object>();

/** Clears legacy render notice deduplication between tests. */
export function resetSelectKitLegacyRenderNotices(): void {
  legacyRenderNotices = new WeakSet();
}

/**
 * Reports a render of a migrated select-kit class after rendering, once per class. A template
 * render has no theme or plugin code on its stack, so the notice names a source only when one is
 * there.
 *
 * @param instance - The component being rendered.
 * @param source - Captured synchronously in init, before deferral loses the caller's stack.
 */
export function deprecateSelectKitLegacyRender(
  instance: object,
  source: ReturnType<typeof identifySource>
): void {
  if (MIGRATED_SELECT_KIT_MODULES.size === 0) {
    return;
  }

  const isMigrated = [...MIGRATED_SELECT_KIT_MODULES].some((path) => {
    const klass = selectKitModules[`./components/${path}`]?.default;
    return typeof klass === "function" && instance instanceof klass;
  });
  if (!isMigrated) {
    return;
  }

  const siteSettings: unknown = getOwner(instance)?.lookup(
    "service:site-settings"
  );
  if (
    !siteSettings ||
    typeof siteSettings !== "object" ||
    !("enable_new_select_controls" in siteSettings) ||
    !siteSettings.enable_new_select_controls
  ) {
    return;
  }

  if (legacyRenderNotices.has(instance.constructor)) {
    return;
  }
  legacyRenderNotices.add(instance.constructor);

  schedule("afterRender", () => {
    deprecated(
      "Core renders the new select controls for this family while `enable_new_select_controls` is on, so this select-kit render is a third-party use that will stop working when select-kit is removed. Move to the new select controls.",
      {
        id: "discourse.legacy-select.select-kit-render",
        since: "2026.12.0",
        url: SELECT_CONTROLS_UPGRADE_URL,
        source,
      }
    );
  });
}

/**
 * Reports an `api.modifySelectKit` registration while the flag is on, when its identifier reaches
 * a migrated select-kit component. Core renders the new select controls there, and they never run
 * these callbacks. The callbacks still reach any select-kit component that renders.
 *
 * @param identifier - The select-kit identifier the callbacks target.
 * @param source - The plugin, theme, or core code that registered them.
 * @param siteSettings - The site settings, read for `enable_new_select_controls`.
 */
export function deprecateModifySelectKit(
  identifier: string,
  source: CustomizationSource,
  siteSettings: { enable_new_select_controls?: boolean } | undefined
): void {
  if (
    MIGRATED_SELECT_KIT_MODULES.size === 0 ||
    !siteSettings?.enable_new_select_controls
  ) {
    return;
  }

  // A select-kit class answers to its own identifiers and to those of every class it extends.
  const reached = [...MIGRATED_SELECT_KIT_MODULES].filter((path) => {
    const klass = selectKitModules[`./components/${path}`]?.default as
      | { prototype?: { pluginApiIdentifiers?: string[] } }
      | undefined;
    return klass?.prototype?.pluginApiIdentifiers?.includes(identifier);
  });
  if (reached.length === 0) {
    return;
  }

  deprecated(
    `\`api.modifySelectKit("${identifier}")\` no longer reaches ${reached.join(", ")} while \`enable_new_select_controls\` is on, because core renders the new select controls there. Customize them with \`api.registerValueTransformer("d-select-extensions", …)\` instead.`,
    {
      id: MODIFY_SELECT_KIT_DEPRECATION_ID,
      since: "2026.12.0",
      url: SELECT_CONTROLS_UPGRADE_URL,
      source: noticeSourceFor(source),
    }
  );
}

/**
 * Reports a patch on a migrated select-kit class while the flag is on. Call it after the patch is
 * applied, since the report can throw.
 *
 * Only an exact match counts: a subclass defined elsewhere keeps rendering select-kit, so a patch
 * on it keeps working.
 *
 * @param klass - The resolved factory that was patched.
 * @param resolverName - The name the patch targeted, for the message.
 * @param apiName - `modifyClass` or `modifyClassStatic`, for the message.
 * @param source - The plugin, theme, or core code that made the patch.
 * @param lookup - Looks up a container entry. Only called once the target is known to be
 *   migrated, since a lookup instantiates and caches the entry, which would stop it being patched.
 */
export function deprecateSelectKitModifyClass(
  klass: { class: unknown },
  resolverName: string,
  apiName: string,
  source: CustomizationSource,
  lookup: (path: string) => unknown
): void {
  if (MIGRATED_SELECT_KIT_MODULES.size === 0) {
    return;
  }

  const isMigrated = [...MIGRATED_SELECT_KIT_MODULES].some(
    (path) => selectKitModules[`./components/${path}`]?.default === klass.class
  );
  if (!isMigrated) {
    return;
  }

  const siteSettings = lookup("service:site-settings") as
    | { enable_new_select_controls?: boolean }
    | undefined;
  if (!siteSettings?.enable_new_select_controls) {
    return;
  }

  deprecated(
    `\`api.${apiName}\` on \`${resolverName}\` no longer affects core's dropdowns while \`enable_new_select_controls\` is on, because they render the new select controls instead of this select-kit class. Customize the new controls through their supported APIs instead.`,
    {
      id: SELECT_KIT_MODIFY_CLASS_DEPRECATION_ID,
      since: "2026.12.0",
      url: SELECT_CONTROLS_UPGRADE_URL,
      source: noticeSourceFor(source),
    }
  );
}
