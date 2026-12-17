import { module, test } from "qunit";
import { ADMIN_IA_SECTIONS } from "discourse/admin/lib/admin-ia";
import {
  findAdminIaSection,
  visibleAdminIaSections,
} from "discourse/admin/lib/admin-ia-registry";
import { ADMIN_NAV_MAP } from "discourse/lib/sidebar/admin-nav-map";

// Links today's sidebar adds at runtime, outside ADMIN_NAV_MAP.
const CONDITIONAL_LINKS = [
  {
    name: "admin_customize_form_templates",
    route: "adminCustomizeFormTemplates",
  },
  { name: "admin_gifs", route: "adminConfig.gifs.settings" },
  { name: "admin_upcoming_changes", route: "adminConfig.upcomingChanges" },
];

const tabs = ADMIN_IA_SECTIONS.flatMap((s) => s.items).flatMap(
  (item) => item.tabs ?? []
);

function covered(link) {
  return tabs.some(
    (tab) =>
      (link.href && tab.href === link.href) ||
      tab.covers?.includes(link.route) ||
      (tab.route === link.route &&
        tab.routeModels?.[0] === link.routeModels?.[0])
  );
}

const todaysLinks = [
  ...ADMIN_NAV_MAP.flatMap((section) => section.links).flatMap((link) => [
    link,
    ...(link.links ?? []),
  ]),
  ...CONDITIONAL_LINKS,
];

module("Unit | Lib | admin IA parity", function () {
  test("every page in today's admin sidebar has a home in the new IA", function (assert) {
    const missing = todaysLinks.filter((link) => !covered(link));
    assert.deepEqual(
      missing.map((link) => link.name),
      []
    );
  });

  test("tabs either show settings or open a page", function (assert) {
    const dead = tabs.filter(
      (tab) => !tab.hasSettings && !tab.route && !tab.href
    );
    assert.deepEqual(
      dead.map((tab) => tab.id),
      []
    );
  });

  test("moderators can still reach every page today's sidebar gives them", function (assert) {
    const moderatorTabs = tabs.filter((tab) => tab.moderator);
    const missing = todaysLinks
      .filter((link) => link.moderator)
      .filter(
        (link) =>
          !moderatorTabs.some(
            (tab) =>
              tab.covers?.includes(link.route) ||
              (tab.route === link.route &&
                tab.routeModels?.[0] === link.routeModels?.[0])
          )
      );

    assert.deepEqual(
      missing.map((link) => link.name),
      []
    );
  });

  test("Moderation lists everything moderators can use", function (assert) {
    const moderator = { admin: false, moderator: true };
    const listed = findAdminIaSection("moderation", moderator).items.map(
      (item) => item.canonicalItem ?? item.id
    );
    const usable = visibleAdminIaSections(moderator)
      .flatMap((section) => section.items)
      .filter((item) => !item.shortcut)
      .map((item) => item.id);

    assert.deepEqual(
      usable.filter((id) => !listed.includes(id)),
      []
    );
  });
});
