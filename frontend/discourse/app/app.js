import "./global-compat.js";
import "./setup-deprecation-workflow.js";
import "./array-shim.js";
import "decorator-transforms/globals";
import "./loader-shims.js";
import "./ui-kit-shims.js";
import "./module-shims.js";
import "./discourse-common-loader-shims.js";
import coreModules, { routes as coreRouteBundles } from "virtual:core-modules";
import { registerDiscourseImplicitInjections } from "discourse/lib/implicit-injections";
import { registerSettings } from "discourse/lib/theme-settings-store";
import { defineModules } from "./lib/loader-shim.js";

// Register Discourse's standard implicit injections on common framework classes.
registerDiscourseImplicitInjections();

import { DEBUG } from "@glimmer/env";
import Application from "@ember/application";
import { VERSION } from "@ember/version";
import setupInspector from "@embroider/legacy-inspector-support/ember-source-4.12";
import { importSync } from "@embroider/macros";
import deprecated from "discourse/lib/deprecated";
import { normalizeEmberEventHandling } from "discourse/lib/ember-events";
import { isRailsTesting, isTesting } from "discourse/lib/environment";
import {
  populatePreloadStore,
  readPreloadedData,
} from "discourse/lib/preload-store";
import { buildResolver } from "discourse/resolver";

populatePreloadStore();

defineModules(null, coreModules);

window._embroiderRouteBundles_ = [...coreRouteBundles];

import dialogHolderCompatModules from "discourse/dialog-holder/compat-modules";

defineModules("discourse/dialog-holder", dialogHolderCompatModules);

import floatKitCompatModules from "discourse/float-kit/compat-modules";

defineModules("discourse/float-kit", floatKitCompatModules);

import selectKitCompatModules from "discourse/select-kit/compat-modules";

defineModules("discourse/select-kit", selectKitCompatModules);

import truthHelpersCompatModules from "discourse/truth-helpers/compat-modules";

defineModules("discourse/truth-helpers", truthHelpersCompatModules);

const _pluginCallbacks = [];
let _unhandledThemeErrors = [];

window.moduleBroker = {
  // Plugin and theme code awaits this before its lookups, because core modules outside the boot
  // bundle are only registered by name once something loads them.
  async load(moduleNames) {
    const resolverNames = moduleNames.filter((name) => name.includes(":"));
    const names = moduleNames.filter((name) => !name.includes(":"));

    const missing = names.filter((name) => !require.has(name));
    await Promise.all([
      loadRouteBundlesFor(resolverNames),
      missing.length && loadModules(missing),
    ]);
  },
  lookup(moduleName, optional = false, exportNames = []) {
    if (optional && !require.has(moduleName)) {
      return {};
    }

    const module = require(moduleName);

    for (const name of exportNames) {
      if (!(name in module)) {
        // TODO (discourse.missing-module-export): throw instead, so the importing theme or plugin fails to load
        deprecated(
          `"${moduleName}" has no export named "${name}". In a future release, this import will stop the theme or plugin from loading.`,
          {
            id: "discourse.missing-module-export",
            since: "2026.11.0-latest",
          }
        );
      }
    }

    return module;
  },
};

async function loadModules(names) {
  const { default: loaders } = await import("virtual:core-lazy-modules");

  await Promise.all(
    names.map(async (name) => {
      // A folder's index module is imported by the folder's name.
      const key = [name, `${name}/index`].find(
        (candidate) => loaders[candidate]
      );
      if (!key) {
        return;
      }

      const module = await loaders[key]();
      if (!require.has(key)) {
        define(key, () => module);
      }
    })
  );
}

// Defines a route bundle's modules without running its setup, which the router does on entering it.
async function loadRouteBundlesFor(resolverNames) {
  const bundles = new Set();
  for (const resolverName of resolverNames) {
    const segments = resolverName.split(":")[1].split("/");
    const bundle = segments
      .map((_, i) => segments.slice(0, segments.length - i).join("."))
      .map((name) =>
        window._embroiderRouteBundles_.find(
          (candidate) => candidate.modules && candidate.names.includes(name)
        )
      )
      .find(Boolean);
    if (bundle) {
      bundles.add(bundle);
    }
  }

  await Promise.all(
    [...bundles].map(async (bundle) => {
      const { default: modules } = await bundle.modules();
      for (const [key, module] of Object.entries(modules)) {
        if (!require.has(key)) {
          define(key, () => module);
        }
      }
    })
  );
}

// `Resolver#addModules` expects the same namespacing as the eager modules.
function registerRouteBundles(bundle, prefix) {
  window._embroiderRouteBundles_ ??= [];

  for (const { names, load } of bundle.routes ?? []) {
    window._embroiderRouteBundles_.push({
      names,
      load: async () => {
        const routeModules = (await load()).default;

        return {
          default: Object.fromEntries(
            Object.entries(routeModules).map(([key, mod]) => [
              `${prefix}/${key}`,
              mod,
            ])
          ),
        };
      },
    });
  }
}

async function loadThemeFromModulePreload(link) {
  const themeId = link.dataset.themeId;
  try {
    const bundle = await import(/* @vite-ignore */ link.href);
    for (const [key, mod] of Object.entries(bundle.compatModules)) {
      define(`discourse/theme-${themeId}/${key}`, () => mod);
    }
    registerRouteBundles(bundle, `discourse/theme-${themeId}`);
  } catch (error) {
    // eslint-disable-next-line no-console
    console.error(
      `Failed to load theme ${link.dataset.themeId} from ${link.href}`,
      window.Testem ? String(error) : error
    );

    if (DEBUG && (isRailsTesting() || isTesting())) {
      throw new Error(error, { cause: error });
    }

    fireThemeErrorEvent({ themeId: link.dataset.themeId, error });
  }
}

async function loadPluginFromModulePreload(link) {
  const pluginName = link.dataset.pluginName;
  try {
    const bundle = await import(/* @vite-ignore */ link.href);
    for (const [key, mod] of Object.entries(bundle.compatModules)) {
      define(`discourse/plugins/${pluginName}/${key}`, () => mod);
    }
    registerRouteBundles(bundle, `discourse/plugins/${pluginName}`);
  } catch (error) {
    if (DEBUG) {
      if (isRailsTesting() || isTesting()) {
        throw new Error(error, { cause: error });
      }

      let { addError } = importSync("discourse/static/development-error");
      addError(error, link.dataset.pluginName, link.href);
    }

    // eslint-disable-next-line no-console
    console.error(
      `Failed to load plugin ${link.dataset.pluginName} from ${link.href}`,
      String(error)
    );
  }
}

function registerPreloadedThemeSettings() {
  try {
    const preloaded = readPreloadedData();
    const activatedThemes = JSON.parse(preloaded.activatedThemes);
    for (const [themeId, info] of Object.entries(activatedThemes)) {
      registerSettings(parseInt(themeId, 10), info.settings);
    }
  } catch (error) {
    // eslint-disable-next-line no-console
    console.error("Failed to register preloaded theme settings", error);
  }
}

export async function loadThemesAndPlugins() {
  registerPreloadedThemeSettings();

  const promises = [
    ...[
      ...document.querySelectorAll("link[rel=modulepreload][data-theme-id]"),
    ].map(loadThemeFromModulePreload),
    ...[
      ...document.querySelectorAll("link[rel=modulepreload][data-plugin-name]"),
    ].map(loadPluginFromModulePreload),
  ];

  await Promise.all(promises);
}

export async function loadAdmin() {
  defineModules(
    "discourse/admin",
    (
      await import(
        /* dynamicChunkName: "admin" */ "discourse/admin/compat-modules"
      )
    ).default
  );
}

class Discourse extends Application {
  modulePrefix = "discourse";
  rootElement = "#main";

  inspector = setupInspector(this);

  customEvents = {
    paste: "paste",
  };

  Resolver = buildResolver("discourse");

  // Start up the Discourse application by running all the initializers we've defined.
  start() {
    printDebugInfo();

    document.querySelectorAll("noscript").forEach((el) => el.remove());

    // Rewire event handling to eliminate event delegation for better compat
    // between Glimmer and Classic components.
    normalizeEmberEventHandling(this);

    if (Error.stackTraceLimit) {
      // We need Errors to have full stack traces for `lib/source-identifier`
      Error.stackTraceLimit = Infinity;
    }

    // Our scroll-manager service takes care of storing and restoring scroll position.
    // Disable browser handling:
    window.history.scrollRestoration = "manual";

    loadInitializers(this);
  }

  ready() {
    performance.mark("discourse-ready");
  }

  _registerPluginCode(version, code) {
    _pluginCallbacks.push({ version, code });
  }
}

function moduleThemeId(moduleName) {
  const match = moduleName.match(/^discourse\/theme\-(-?\d+)\//);
  if (match) {
    return parseInt(match[1], 10);
  }
}

function fireThemeErrorEvent({ themeId, error }) {
  const event = new CustomEvent("discourse-error", {
    cancelable: true,
    detail: { themeId, error },
  });

  const unhandled = document.dispatchEvent(event);

  if (unhandled) {
    _unhandledThemeErrors.push(event);
  }
}

export function getAndClearUnhandledThemeErrors() {
  const copy = _unhandledThemeErrors;
  _unhandledThemeErrors = [];
  return copy;
}

/**
 * Logic for loading initializers. Similar to ember-cli-load-initializers, but
 * has some discourse-specific logic to handle loading initializers from
 * plugins and themes.
 */
function loadInitializers(app) {
  let initializers = [];
  let instanceInitializers = [];

  let discourseInitializers = [];
  let discourseInstanceInitializers = [];

  for (let moduleName of Object.keys(requirejs.entries)) {
    if (moduleName.startsWith("discourse/") && !moduleName.endsWith("-test")) {
      // In discourse core, initializers follow standard Ember conventions
      if (moduleName.startsWith("discourse/initializers/")) {
        initializers.push(moduleName);
      } else if (moduleName.startsWith("discourse/instance-initializers/")) {
        instanceInitializers.push(moduleName);
      } else {
        // https://meta.discourse.org/t/updating-our-initializer-naming-patterns/241919
        //
        // For historical reasons, the naming conventions in plugins and themes
        // differs from Ember:
        //
        // | Ember                 | Discourse          |                        |
        // | initializers          | pre-initializers   | runs once per app load |
        // | instance-initializers | (api-)initializers | runs once per app boot |
        //
        // In addition, the arguments to the initialize function is different –
        // Ember initializers get either the `Application` or `ApplicationInstance`
        // as the only argument, but the "discourse style" gets an extra container
        // argument preceding that.

        const themeId = moduleThemeId(moduleName);

        if (
          themeId !== undefined ||
          moduleName.startsWith("discourse/plugins/")
        ) {
          if (moduleName.includes("/pre-initializers/")) {
            discourseInitializers.push([moduleName, themeId]);
          } else if (
            moduleName.includes("/initializers/") ||
            moduleName.includes("/api-initializers/")
          ) {
            discourseInstanceInitializers.push([moduleName, themeId]);
          }
        }
      }
    }
  }

  for (let moduleName of initializers) {
    app.initializer(resolveInitializer(moduleName));
  }

  for (let moduleName of instanceInitializers) {
    app.instanceInitializer(resolveInitializer(moduleName));
  }

  for (let [moduleName, themeId] of discourseInitializers) {
    app.initializer(resolveDiscourseInitializer(moduleName, themeId));
  }

  for (let [moduleName, themeId] of discourseInstanceInitializers) {
    app.instanceInitializer(resolveDiscourseInitializer(moduleName, themeId));
  }

  // Plugins that are registered via `<script>` tags.
  for (let [i, callback] of _pluginCallbacks.entries()) {
    app.instanceInitializer({
      name: `_discourse_plugin_${i}`,
      after: "inject-objects",
      initialize: () =>
        import("discourse/lib/plugin-api").then(({ withPluginApi }) =>
          withPluginApi(callback.version, callback.code)
        ),
    });
  }
}

function resolveInitializer(moduleName) {
  const module = require(moduleName, null, null, true);

  if (!module) {
    throw new Error(moduleName + " must export an initializer.");
  }

  const initializer = module["default"];

  if (!initializer) {
    throw new Error(moduleName + " must have a default export");
  }

  if (!initializer.name) {
    initializer.name = moduleName.slice(moduleName.lastIndexOf("/") + 1);
  }

  return initializer;
}

function resolveDiscourseInitializer(moduleName, themeId) {
  let initializer;

  try {
    initializer = resolveInitializer(moduleName);
  } catch (error) {
    if (!themeId || isTesting()) {
      throw error;
    } else {
      fireThemeErrorEvent({ themeId, error });
      return;
    }
  }

  const oldInitialize = initializer.initialize;

  initializer.initialize = (app) => {
    try {
      return oldInitialize.call(initializer, app.__container__, app);
    } catch (error) {
      if (!themeId || isTesting()) {
        throw error;
      } else {
        fireThemeErrorEvent({ themeId, error });
      }
    }
  };

  return initializer;
}

let printedDebugInfo = false;
function printDebugInfo() {
  if (printedDebugInfo || isTesting()) {
    return;
  }

  let str = "ℹ️ ";

  const generator = document.querySelector("meta[name=generator]")?.content;
  const parts = generator?.split(" ");
  if (parts) {
    const discourseVersion = parts[1];
    const gitVersion = parts[5]?.substr(0, 10);
    str += `Discourse v${discourseVersion} — https://github.com/discourse/discourse/commits/${gitVersion} — `;
  }

  str += `Ember v${VERSION}`;

  // eslint-disable-next-line no-console
  console.log(str);

  printedDebugInfo = true;
}

export default Discourse;
