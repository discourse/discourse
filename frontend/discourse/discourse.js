import { DEBUG } from "@glimmer/env";
import App, {
  loadAdmin,
  loadNewInitializers,
  loadPluginFromModulePreload,
  loadThemesAndPlugins,
  registerPreloadedThemeSettings,
} from "discourse/app";
import { isRailsTesting } from "discourse/lib/environment";

(async function () {
  if (window.unsupportedBrowser) {
    throw "Unsupported browser detected";
  }

  let element = document.querySelector(
    `meta[name="discourse/config/environment"]`
  );
  const config = JSON.parse(
    decodeURIComponent(element.getAttribute("content"))
  );

  performance.mark("discourse-init");

  const warmEnabled =
    DEBUG &&
    isRailsTesting() &&
    Boolean(
      document.querySelector(
        '#data-discourse-setup[data-warm-system-runtime="true"]'
      )
    );
  const warmShellId = warmEnabled ? crypto.randomUUID() : null;
  if (warmShellId) {
    window.__discourseWarmShellId = warmShellId;
  }

  if (document.querySelector('#data-discourse-setup[data-is-staff="true"]')) {
    await loadAdmin();
  }

  await loadThemesAndPlugins();

  if (DEBUG && warmEnabled) {
    const { installWarmSystemRuntime } =
      await import("discourse/static/testing/system-test-warm-runtime");
    installWarmSystemRuntime({
      App,
      config,
      shellId: warmShellId,
      loadAdmin,
      loadNewInitializers,
      loadPluginFromModulePreload,
      registerPreloadedThemeSettings,
    });
  } else {
    const app = App.create(config.detail);
    app.start();
  }
})();
