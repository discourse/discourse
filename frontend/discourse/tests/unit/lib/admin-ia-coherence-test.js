import { setupTest } from "ember-qunit";
import { module, test } from "qunit";
import { ADMIN_IA_SECTIONS } from "discourse/admin/lib/admin-ia";
import {
  adminTabKind,
  jumpsOut,
  opensElsewhere,
} from "discourse/admin/lib/admin-ia-destination";
import { ADMIN_IA_NAV_SECTIONS } from "discourse/lib/admin-ia-sections";

// All settings is its own page by design: every setting, filtered by tab.
const OWN_PAGE = ["all-settings/settings"];

// Features of the IA handoff that have no page yet.
const COMING_SOON = ["invites", "domain"];

const items = ADMIN_IA_SECTIONS.flatMap((section) => section.items);

const kinds = (item) => (item.tabs ?? []).map((tab) => adminTabKind(item, tab));

// Features whose tabs break a rule below, as `item: kinds`.
const breaking = (rule) =>
  items
    .filter((item) => item.tabs?.length && !rule(kinds(item), item))
    .map((item) => `${item.id}: ${kinds(item).join(", ")}`);

// A feature's routes, for the sidebar to highlight it on its pages.
const routesOf = (tabs) =>
  [
    ...new Set(
      tabs.flatMap((tab) => [
        ...(tab.route ? [tab.route] : []),
        ...(tab.covers ?? []),
        ...(tab.details ?? []),
      ])
    ),
  ].sort();

// What the sidebar needs of a feature (admin-ia-sections.js).
function navItem(item) {
  const nav = { id: item.id, icon: item.icon };
  if (!item.tabs?.length) {
    nav.empty = true;
  }
  const routes = routesOf(item.tabs ?? []);
  if (routes.length) {
    nav.routes = routes;
  }
  if (item.moderator) {
    nav.moderator = true;
  }
  return nav;
}

module("Unit | Lib | admin IA coherence", function () {
  // The sidebar ships in the app bundle and can't import the admin registry,
  // so it keeps its own copy of the sections; `plugins` is the sidebar's own.
  test("the sidebar's copy of the sections matches the registry", function (assert) {
    const expected = ADMIN_IA_SECTIONS.map((section) => ({
      id: section.id,
      icon: section.icon,
      routes: routesOf(section.items.flatMap((item) => item.tabs ?? [])),
      items: section.items.map(navItem),
      ...(section.items.some((item) => item.moderator)
        ? { moderator: true }
        : {}),
    }));
    const actual = ADMIN_IA_NAV_SECTIONS.map((section) => {
      const copy = { ...section };
      delete copy.plugins;
      return copy;
    });

    assert.deepEqual(actual, expected);
  });

  test("every tab renders inside its feature page, apart from the listed ones", function (assert) {
    const leaving = items
      .flatMap((item) =>
        (item.tabs ?? [])
          .filter((tab) => opensElsewhere(item, tab))
          .map((tab) => `${item.id}/${tab.id}`)
      )
      .sort();

    assert.deepEqual(leaving, OWN_PAGE);
  });

  test("no tab sends you to today's page with a Manage button", function (assert) {
    const jumping = items
      .flatMap((item) =>
        (item.tabs ?? [])
          .filter((tab) => jumpsOut(item, tab))
          .map((tab) => `${item.id}/${tab.id}`)
      )
      .sort();

    assert.deepEqual(jumping, []);
  });

  test("an Overview, when there is one, is the first tab", function (assert) {
    assert.deepEqual(
      breaking((k) => !k.includes("overview") || k[0] === "overview"),
      []
    );
  });

  test("a feature never opens on a dense list", function (assert) {
    assert.deepEqual(
      breaking((k) => k[0] !== "dense_list"),
      []
    );
  });

  test("the Advanced tab is the last one, and for admins only", function (assert) {
    assert.deepEqual(
      breaking(
        (k, item) =>
          !item.tabs.some((tab) => tab.advanced) ||
          (item.tabs.at(-1).advanced &&
            !item.tabs.some((tab) => tab.advanced && tab.moderator))
      ),
      []
    );
  });

  test("no tab is only a link to today's page", function (assert) {
    assert.deepEqual(
      breaking((k) => !k.includes("link")),
      []
    );
  });

  test("only the listed features are still coming soon", function (assert) {
    assert.deepEqual(
      breaking((k) => !k.includes("stub")),
      COMING_SOON.map((id) => `${id}: stub`)
    );
  });
});

module("Unit | Lib | admin IA coherence | routes", function (hooks) {
  setupTest(hooks);

  // A plugin's tab may name a route its turned-off plugin doesn't load (the
  // registry leaves it out), but a core tab's route must exist.
  test("every core tab opens a route the app has", function (assert) {
    this.owner.setupRouter();
    const router = this.owner.lookup("service:router");

    const missing = items.flatMap((item) =>
      (item.tabs ?? [])
        .filter((tab) => tab.route && !tab.plugin)
        .filter((tab) => {
          try {
            router.urlFor(tab.route, ...(tab.routeModels ?? []));
            return false;
          } catch {
            return true;
          }
        })
        .map((tab) => `${item.id}/${tab.id}: ${tab.route}`)
    );

    assert.deepEqual(missing, []);
  });
});
