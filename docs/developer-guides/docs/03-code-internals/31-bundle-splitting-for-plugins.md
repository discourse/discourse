---
title: Bundle splitting for plugins
short_title: Bundle splitting
id: bundle-splitting
---

By default, every javascript module in a plugin is loaded when Discourse boots. This guide describes the `staticModules` system, which allows code to be automatically loaded on-demand, thereby improving initial boot times.

This system is currently available to plugins. Theme support will come later

## Enable static modules

Add a `frontend` section to your plugin's `about.json`:

```json
{
  "frontend": {
    "staticModules": true
  }
}
```

Two things happen:

Your components, helpers, modifiers and lib code stop being loaded automatically. Instead, they are only loaded when referenced by an import in other code.

Your routes, controllers & templates move into a separate bundle which loads on demand.

## Group your routes

With `staticModules` on, all the routes in your plugin will go into one bundle. That is usually what you want.

To split further, name a bundle on a route. The route and everything under it go in that bundle:

```js
export default function () {
  this.route("chat", { bundleName: "chat" }, function () {
    this.route("channel", { path: "/c/:title/:id" });
  });

  this.route("chat-settings", { bundleName: "chat-settings" });
}
```

Here `chat` and `chat.channel` load together, and `chat-settings` loads separately.

If a map mounts on another route and all of its routes belong in the same bundle, name it once on the map instead:

```js
export default {
  resource: "admin.adminPlugins.show",
  bundleName: "workflows-admin",

  map() {
    this.route("workflows", { path: "workflows" });
    this.route("workflows-variables", { path: "variables" });
  },
};
```

## Manually loading code on-demand

Bundling is automatic for routes only. Anything imported from an initializer, connector or service is loaded eagerly.

When a component is large and rarely shown, wrap it with `lazyComponent`. Its code then loads the first time it renders:

```gjs
import lazyComponent from "discourse/lib/lazy-component";

const ComplexChart = lazyComponent(() => import("../components/complex-chart"));

<template><ComplexChart @data={{@data}} /></template>
```

The wrapper passes its arguments and attributes through to the loaded component, but not its blocks. If the code takes more than a moment to load, it shows a loading spinner. Pass `{ loading: SomeComponent }` to show something else, or `{ loading: null }` to show nothing. If the code fails to load, it shows an error and tries again the next time it renders.

Inside a `DModal`, a lazy component renders after the modal has focused its first input. Add the `dAutoFocus` modifier to an input in it that needs focus.

The path must be a literal, so that the build can find it. To pull in a group of modules with one import, re-export them from a single module and import that.

### Modals

Pass `modal.show` a function that imports the modal, in place of the modal itself. The modal service loads the code, then shows the modal. If the code takes more than a moment to load, it shows a loading modal first. If the code fails to load, it shows an error in the modal.

```js
this.modal.show(() => import("../components/modal/report-modal"), {
  model: this.report,
});
```

Write the modal as one component, as usual.

### Menus

Show the menu straight away, and make its component lazy:

```js
const ReportMenu = lazyComponent(() => import("../components/report-menu"));

this.menu.show(trigger, { identifier: "report-menu", component: ReportMenu });
```

### Tests

`lazyComponent`, `DAsyncContent` and `modal.show` with an import function register test waiters, so test helpers such as `render` and `click` wait for the code to load. If you call `import()` yourself, wrap the promise in `waitForPromise`:

```js
import { waitForPromise } from "@ember/test-waiters";

await waitForPromise(import("./my-module"));
```

Controllers and routes in a route bundle are not registered until their route loads. A unit test that looks one up must register it first:

```js
import MyController from "discourse/plugins/my-plugin/discourse/controllers/my-page";

hooks.beforeEach(function () {
  this.owner.register("controller:my-page", MyController);
});
```

## Sharing code with other themes and plugins

Enabling `staticModules` puts a boundary around your plugin. If another plugin or theme needs to import one of your modules, list it under `exports` in `about.json`:

```json
{
  "frontend": {
    "staticModules": true,
    "exports": {
      "discourse/components/chat-channel": "discourse/components/chat-channel",
      "discourse/models/chat-channel": "discourse/models/chat-channel"
    }
  }
}
```

The key is the name other plugins import by, and the value is the module behind it. Keeping the two apart means you can move a module without breaking anyone, and you can export the same module under more than one name. Other plugins reach these as `discourse/plugins/<your-plugin>/<key>`.

Adding a module here will cause it to be eagerly loaded when the application boots, and therefore carries a performance cost. Consider providing an asynchronous-friendly entrypoint for any shared components/libs, so that most code is only loaded on the first use.

## Route map syntax

Route maps are statically analyzed during the build, so it's important for them to use simple syntax. Route maps must only include `this.route` calls, with literal string names and options.

This means no conditionals, no loops, and no values read from settings, services, or imports. If the build cannot parse your map, your plugin will fail to compile.

## Compatibility

When using staticModules, you should avoid using these legacy features:

- `templateName`/`controllerName` overrides in routes

- Injecting controllers or routes via `@controller` or `.lookup()`

- Loading components via `.lookup()`

- `requirejs.entries`, `require()`, `define()`

- Loading your plugin's modules from other plugins (except those listed in `exports`)

## Verification

Generated bundles are listed in `app/assets/generated/<your-plugin>/manifest.json` after a build. Discourse will preload the right bundle when a user lands directly on your page.
