import { setupTest } from "ember-qunit";
import { module, test } from "qunit";
import { adminIaSections } from "discourse/admin/lib/admin-ia-registry";
import { adminIaRuleBreaks } from "discourse/admin/lib/admin-ia-rules";
import { logIn } from "discourse/tests/helpers/qunit-helpers";

// All settings is its own page by design; the rest live outside the admin
// (/sidekiq, /logs, /safe-mode, /wizard).
const OWN_PAGE = [
  "all-settings/settings",
  "developer/background-jobs",
  "developer/error-logs",
  "developer/safe-mode",
  "setup-wizard/setup-wizard",
];

// Features of the IA handoff that have no page yet.
const COMING_SOON = ["invites", "domain"];

const coreItems = () =>
  adminIaSections()
    .flatMap((section) => section.items)
    .filter((item) => !item.shortcut);

module("Unit | Lib | admin IA coherence", function (hooks) {
  setupTest(hooks);

  // Tabs only some admins are offered (`requiresUser`) are checked too.
  hooks.beforeEach(function () {
    logIn(this.owner).setProperties({
      can_run_setup_wizard: true,
      can_run_design_wizard: true,
    });
  });

  test("every tab renders inside its feature page, apart from the listed ones", function (assert) {
    assert.deepEqual(adminIaRuleBreaks(coreItems()).opensElsewhere, OWN_PAGE);
  });

  test("an Overview is a feature's first tab", function (assert) {
    assert.deepEqual(adminIaRuleBreaks(coreItems()).overviewFirst, []);
  });

  test("no tab shows settings next to a button to today's page", function (assert) {
    assert.deepEqual(adminIaRuleBreaks(coreItems()).noLinkTabs, []);
  });

  test("only the listed features are still coming soon", function (assert) {
    assert.deepEqual(adminIaRuleBreaks(coreItems()).comingSoon, COMING_SOON);
  });

  test("the rules catch a feature that breaks them", function (assert) {
    const item = {
      id: "example",
      tabs: [
        { id: "settings", hasSettings: true, route: "adminUsers" },
        { id: "overview", overview: true },
      ],
    };

    assert.deepEqual(adminIaRuleBreaks([item]), {
      overviewFirst: ["example: link, overview"],
      noLinkTabs: ["example: link, overview"],
      opensElsewhere: [],
      comingSoon: [],
    });
  });
});
