import { module, test } from "qunit";
import { ADMIN_IA_SECTIONS } from "discourse/admin/lib/admin-ia";
import { opensElsewhere } from "discourse/admin/lib/admin-ia-destination";

// Pages outside the admin app, which can't render inside a feature tab.
const OUTSIDE_ADMIN = [
  "developer/background-jobs",
  "developer/error-logs",
  "developer/safe-mode",
  "setup-wizard/design-wizard",
  "setup-wizard/setup-wizard",
];

// Admin pages that still open on their own, with their own breadcrumb and
// URL. Remove a tab from here once it renders inside its feature page.
const NOT_IN_PLACE_YET = [
  "all-settings/settings",
  "backups/backups",
  "backups/logs",
  "badges/groupings",
  "branding/color-palettes",
  "composer/form-templates",
  "dashboard/engagement",
  "dashboard/highlights",
  "dashboard/search",
  "dashboard/system",
  "dashboard/traffic",
  "email-settings/appearance",
  "email-settings/incoming",
  "embed-on-your-site/crawlers",
  "embed-on-your-site/hosts",
  "embed-on-your-site/posts-and-topics",
  "localization/site-texts",
  "login-and-authentication/discourse-id",
  "manage-account/settings",
  "mcp-server/access",
  "mcp-server/activity",
  "mcp-server/authorizations",
  "mcp-server/capabilities",
  "mcp-server/oauth-clients",
  "plugins/settings",
  "problem-checks/settings",
  "reports/reports",
  "review/queue",
  "review/settings",
  "search/synonyms",
  "support/settings",
  "themes-and-components/theme-site-settings",
  "tracking-and-seo/crawlers",
  "tracking-and-seo/robots-txt",
  "tracking-and-seo/search-engines",
  "updates/manage-updates",
  "updates/upcoming-changes",
  "updates/what-s-new",
  "users/user-fields",
  "welcome-banner/settings",
];

module("Unit | Lib | admin IA coherence", function () {
  test("every tab renders inside its feature page, apart from the listed ones", function (assert) {
    const leaving = ADMIN_IA_SECTIONS.flatMap((section) => section.items)
      .flatMap((item) =>
        (item.tabs ?? [])
          .filter((tab) => opensElsewhere(item, tab))
          .map((tab) => `${item.id}/${tab.id}`)
      )
      .sort();

    assert.deepEqual(leaving, [...OUTSIDE_ADMIN, ...NOT_IN_PLACE_YET].sort());
  });
});
