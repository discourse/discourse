import { setupTest } from "ember-qunit";
import { module, test } from "qunit";
import { adminIaRuleBreaks } from "discourse/admin/lib/admin-ia-rules";
import { pageClassNames } from "discourse/admin/lib/admin-page-class-names";
import { adminIaCoreSections } from "discourse/lib/admin-ia-sections";

// All settings is its own page by design: every setting, filtered by tab.
const OWN_PAGE = ["all-settings/settings"];

// Detail pages that never had a list's classes.
const OWN_CLASSES = ["adminBotsNew"];

// Features of the IA handoff that have no page yet.
const COMING_SOON = ["invites", "domain"];

const coreItems = () =>
  adminIaCoreSections().flatMap((section) => section.items);

module("Unit | Lib | admin IA coherence", function () {
  test("every tab renders inside its feature page, apart from the listed ones", function (assert) {
    assert.deepEqual(adminIaRuleBreaks(coreItems()).opensElsewhere, OWN_PAGE);
  });

  test("no tab sends you to today's page with a Manage button", function (assert) {
    assert.deepEqual(adminIaRuleBreaks(coreItems()).jumpsOut, []);
  });

  test("an Overview, when there is one, is the first tab", function (assert) {
    assert.deepEqual(adminIaRuleBreaks(coreItems()).overviewFirst, []);
  });

  test("a feature never opens on a dense list", function (assert) {
    assert.deepEqual(adminIaRuleBreaks(coreItems()).noDenseListFirst, []);
  });

  test("the Advanced tab is the last one, and for admins only", function (assert) {
    assert.deepEqual(adminIaRuleBreaks(coreItems()).advancedLastForAdmins, []);
  });

  test("no tab is only a link to today's page", function (assert) {
    assert.deepEqual(adminIaRuleBreaks(coreItems()).noLinkTabs, []);
  });

  test("a page under a tab keeps the classes its list's styles are scoped to", function (assert) {
    const pages = coreItems()
      .flatMap((item) => item.tabs ?? [])
      .flatMap((tab) => (tab.plugin ? [] : (tab.details ?? [])));

    assert.true(pages.length > 20);
    assert.deepEqual(
      pages.filter((page) => pageClassNames([page]).length < 2),
      OWN_CLASSES
    );
  });

  test("only the listed features are still coming soon", function (assert) {
    assert.deepEqual(adminIaRuleBreaks(coreItems()).comingSoon, COMING_SOON);
  });
});

module("Unit | Lib | admin IA coherence | routes", function (hooks) {
  setupTest(hooks);

  // A plugin's tab may name a route its turned-off plugin doesn't load (the
  // registry leaves it out), but a core tab's route must exist.
  test("every core tab opens a route the app has", function (assert) {
    this.owner.setupRouter();
    const router = this.owner.lookup("service:router");

    const missing = coreItems().flatMap((item) =>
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
