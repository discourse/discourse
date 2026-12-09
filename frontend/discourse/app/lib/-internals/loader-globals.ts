import deprecated from "discourse/lib/deprecated";

type LoaderGlobal = "require" | "requirejs" | "requireModule" | "define";

const IMPORT_ADVICE =
  'Use `import` instead, with `with { discourseImport: "optional" }` when the module may not exist.';

const PROPERTY_ADVICE: Record<string, string> = {
  has: 'Use an import with `with { discourseImport: "optional" }` and check whether it is set.',
  entries: "Themes and plugins will lose access to the module registry.",
  _eak_seen: "Themes and plugins will lose access to the module registry.",
  unsee: "Themes and plugins will lose access to the module registry.",
  clear: "Themes and plugins will lose access to the module registry.",
  alias: "Themes and plugins will lose access to `define`.",
};

const warned = new Set<string>();

function warn(usage: string, advice: string) {
  if (warned.has(usage)) {
    return;
  }
  warned.add(usage);

  deprecated(`\`${usage}\` is deprecated in themes and plugins. ${advice}`, {
    id: "discourse.loader-globals",
    since: "2026.12.0-latest",
  });
}

function describeArgument(value: unknown) {
  return typeof value === "string" ? JSON.stringify(value) : "…";
}

/**
 * Wraps an AMD loader global so that theme and plugin code using it reports a
 * deprecation, then behaves as the real global.
 *
 * @param name - The global to wrap.
 * @returns A proxy for the global.
 */
export function deprecatedLoaderGlobal(name: LoaderGlobal) {
  const target = (globalThis as Record<string, unknown>)[name] as (
    ...args: unknown[]
  ) => unknown;

  return new Proxy(target, {
    apply(fn, thisArg, args) {
      warn(
        `${name}(${describeArgument(args[0])})`,
        name === "define"
          ? "Themes and plugins will lose access to `define`."
          : IMPORT_ADVICE
      );
      return Reflect.apply(fn, thisArg, args);
    },
    get(fn, property, receiver) {
      if (typeof property === "string" && property in PROPERTY_ADVICE) {
        warn(`${name}.${property}`, PROPERTY_ADVICE[property]);
      }
      return Reflect.get(fn, property, receiver);
    },
  });
}

/** @internal */
export function resetLoaderGlobalWarnings() {
  warned.clear();
}
