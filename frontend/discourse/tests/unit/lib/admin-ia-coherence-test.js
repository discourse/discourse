import { module, test } from "qunit";
import { ADMIN_IA_SECTIONS } from "discourse/admin/lib/admin-ia";
import {
  jumpsOut,
  opensElsewhere,
} from "discourse/admin/lib/admin-ia-destination";

// Pages outside the admin app, which can't render inside a feature tab.
const OUTSIDE_ADMIN = [
  "developer/background-jobs",
  "developer/error-logs",
  "developer/safe-mode",
  "setup-wizard/design-wizard",
  "setup-wizard/setup-wizard",
];

// All settings is its own page by design: every setting, filtered by tab.
const OWN_PAGE = ["all-settings/settings"];

// Tabs that still send you to today's page with a "Manage …" button; each
// should fold into its tab, so this list only shrinks.
const MANAGE_NOT_FOLDED_YET = ["discussion/categories", "discussion/tags"];

const items = ADMIN_IA_SECTIONS.flatMap((section) => section.items);

module("Unit | Lib | admin IA coherence", function () {
  test("every tab renders inside its feature page, apart from the listed ones", function (assert) {
    const leaving = items
      .flatMap((item) =>
        (item.tabs ?? [])
          .filter((tab) => opensElsewhere(item, tab))
          .map((tab) => `${item.id}/${tab.id}`)
      )
      .sort();

    assert.deepEqual(leaving, [...OUTSIDE_ADMIN, ...OWN_PAGE].sort());
  });

  test("no tab sends you to today's page with a Manage button, apart from the listed ones", function (assert) {
    const jumping = items
      .flatMap((item) =>
        (item.tabs ?? [])
          .filter((tab) => jumpsOut(item, tab))
          .map((tab) => `${item.id}/${tab.id}`)
      )
      .sort();

    assert.deepEqual(jumping, MANAGE_NOT_FOLDED_YET);
  });
});
