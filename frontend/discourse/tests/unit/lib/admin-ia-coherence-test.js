import { setupTest } from "ember-qunit";
import { module, test } from "qunit";
import { adminIaSections } from "discourse/admin/lib/admin-ia-registry";
import { adminIaRuleBreaks } from "discourse/admin/lib/admin-ia-rules";
import PreloadStore from "discourse/lib/preload-store";
import { tabSettings } from "discourse/tests/helpers/admin-ia-helpers";
import { logIn } from "discourse/tests/helpers/qunit-helpers";

// All settings is its own page by design: every setting, filtered by tab.
const OWN_PAGE = ["all-settings/settings"];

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

  test("no feature opens on its Advanced list, which comes last and for admins", function (assert) {
    PreloadStore.store("adminTabSettings", tabSettings());

    assert.true(
      coreItems().some((item) => item.tabs.at(-1).advanced),
      "some features get one"
    );
    assert.deepEqual(adminIaRuleBreaks(coreItems()).noDenseListFirst, []);
    assert.deepEqual(adminIaRuleBreaks(coreItems()).advancedLastForAdmins, []);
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
    const advancedFirst = {
      id: "listed",
      tabs: [
        { id: "advanced", advanced: true, hasSettings: true, moderator: true },
        { id: "logo", hasSettings: true },
      ],
    };

    assert.deepEqual(adminIaRuleBreaks([item, advancedFirst]), {
      overviewFirst: ["example: link, overview"],
      noDenseListFirst: ["listed: dense_list, simple_form"],
      advancedLastForAdmins: ["listed: dense_list, simple_form"],
      noLinkTabs: ["example: link, overview"],
      opensElsewhere: [],
      comingSoon: [],
    });
  });
});
