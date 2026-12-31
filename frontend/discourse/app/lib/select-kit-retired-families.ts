import deprecated from "discourse/lib/deprecated";
import { SELECT_CONTROLS_UPGRADE_URL } from "discourse/lib/select-kit-modify-class-deprecation";
import identifySource from "discourse/lib/source-identifier";
import compatModules from "discourse/select-kit/compat-modules";

const MODIFY_CLASS_DEPRECATION_ID = "discourse.legacy-select.modify-class";
const RENDER_DEPRECATION_ID = "discourse.legacy-select.select-kit-render";
const SINCE = "2026.12.0";

/** A select-kit family core no longer renders anywhere. */
interface RetiredFamily {
  /** The family's name, as messages use it after "select-kit's". */
  name: string;
  /** Module paths relative to `select-kit/components`. */
  modules: string[];
  /** What to use instead, as messages name it. */
  replacement: string;
}

/**
 * Families whose core call sites all moved to a replacement. They are reported whatever the new
 * select controls setting says, because core renders them under neither value.
 */
const RETIRED_FAMILIES: RetiredFamily[] = [
  {
    name: "notification level buttons",
    modules: [
      "notifications-button",
      "notifications-button/notifications-button-row",
      "category-notifications-button",
      "group-notifications-button",
      "tag-notifications-button",
      "topic-notifications-options",
    ],
    replacement:
      "`NotificationsTracking`, or its `TopicNotificationsTracking`, `CategoryNotificationsTracking`, `TagNotificationsTracking` and `GroupNotificationsTracking` wrappers",
  },
];

let reportedRenders = new WeakMap<object, Set<string>>();

/** Clears which renders were reported, between tests. */
export function resetRetiredSelectKitRenderNotices(): void {
  reportedRenders = new WeakMap();
}

/**
 * Reports a render of a retired select-kit class, once for each class and source. Call it from the
 * class's `init`, while the stack still shows who rendered it.
 *
 * @param instance - The component being rendered.
 */
export function deprecateRetiredSelectKitRender(instance: object): void {
  const family = RETIRED_FAMILIES.find((candidate) =>
    candidate.modules.some((path) => {
      const klass = moduleClass(path);
      return typeof klass === "function" && instance instanceof klass;
    })
  );
  if (!family) {
    return;
  }

  const source = identifySource();
  const sourceKey = source
    ? JSON.stringify([source.type, "id" in source ? source.id : source.name])
    : "core";
  let sources = reportedRenders.get(instance.constructor);
  if (!sources) {
    sources = new Set();
    reportedRenders.set(instance.constructor, sources);
  }
  if (sources.has(sourceKey)) {
    return;
  }
  sources.add(sourceKey);

  deprecated(
    `Core no longer renders select-kit's ${family.name}, and they will be removed. Use ${family.replacement} instead.`,
    {
      id: RENDER_DEPRECATION_ID,
      since: SINCE,
      url: SELECT_CONTROLS_UPGRADE_URL,
    }
  );
}

/**
 * Reports an `api.modifyClass` or `api.modifyClassStatic` patch on a retired select-kit class,
 * which no longer changes anything core renders. Call it after the patch is applied, so the patch
 * still reaches a plugin's or theme's own renders when the deprecation throws.
 *
 * Only the exact classes count: a subclass defined elsewhere is reported when it renders.
 *
 * @param klass - The resolved factory that was patched.
 * @param resolverName - The name the patch targeted, for the message.
 * @param apiName - `modifyClass` or `modifyClassStatic`, for the message.
 */
export function deprecateRetiredSelectKitModifyClass(
  klass: { class: unknown },
  resolverName: string,
  apiName: string
): void {
  const family = RETIRED_FAMILIES.find((candidate) =>
    candidate.modules.some((path) => moduleClass(path) === klass.class)
  );
  if (!family) {
    return;
  }

  deprecated(
    `\`api.${apiName}\` on \`${resolverName}\` has no effect on core, which no longer renders select-kit's ${family.name}. Use ${family.replacement} instead.`,
    {
      id: MODIFY_CLASS_DEPRECATION_ID,
      since: SINCE,
      url: SELECT_CONTROLS_UPGRADE_URL,
    }
  );
}

function moduleClass(path: string): unknown {
  // Read on each call: `compat-modules` can still be loading when this module loads.
  const modules = compatModules as Record<
    string,
    { default?: unknown } | undefined
  >;
  return modules[`./components/${path}`]?.default;
}
