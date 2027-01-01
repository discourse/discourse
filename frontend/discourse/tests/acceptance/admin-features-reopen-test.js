import { click, currentURL, find, settled, visit } from "@ember/test-helpers";
import { test } from "qunit";
import { adminFeatureUrl } from "discourse/tests/helpers/admin-ia-helpers";
import pretender from "discourse/tests/helpers/create-pretender";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";

const LOGS = ["sent", "skipped", "bounced", "received", "rejected"];

// A list's tab, the filters it's opened with and those still there when a link
// opens it again, as on today's page.
const LISTS = [
  {
    tab: ["users", "all-users"],
    filters: "filter=sam&order=created&asc=true",
  },
  {
    tab: ["users", "all-users"],
    filters: "list=new&username=sam&activation=not_activated",
  },
  ...LOGS.map((log) => ({
    tab: ["email-logs", log],
    filters: "user=sam&type=digest",
  })),
  {
    tab: ["email-settings", "templates"],
    filters: "filter=login&overridden=true",
  },
  {
    tab: ["plugins", "settings"],
    filters: "filter=chat",
  },
  {
    tab: ["reports", "reports"],
    filters: "filter=signups&group=other",
  },
  {
    tab: ["badges", "badges"],
    filters: "filter=auto",
  },
  {
    tab: ["branding", "color-palettes"],
    filters: "filter=dark&type=user_selectable",
  },
  {
    tab: ["themes-and-components", "components"],
    filters: "filter=air&status=used",
  },
  {
    tab: ["updates", "upcoming-changes"],
    filters: "changeNamesFilter=foo&status=beta&type=feature&sort=name",
    kept: "changeNamesFilter=foo",
  },
  {
    tab: ["groups", "all-groups"],
    filters: "filter=team&order=name&type=public",
    kept: "filter=team&order=name&type=public",
  },
  {
    tab: ["logs-and-screening", "search-logs"],
    filters: "period=daily&searchType=header",
    kept: "period=daily&searchType=header",
  },
  {
    tab: ["localization", "site-texts"],
    filters: "overridden=true&q=foo",
    kept: "overridden=true&q=foo",
  },
  {
    tab: ["watched-words", "block"],
    filters: "filter=li",
    kept: "filter=li",
  },
  {
    tab: ["api-keys", "api-keys"],
    filters: "username=sam&order=created_at&created_from=2026-01-01",
    kept: "order=created_at&username=sam",
  },
  {
    tab: ["updates", "what-s-new"],
    filters: "scrollTo=foo",
    kept: "scrollTo=foo",
  },
];

function lists(needs) {
  needs.user({ admin: true });
  needs.pretender((server, helper) => {
    const empty = (url, body) => server.get(url, () => helper.response(body));

    for (const list of ["active", "new", "staff"]) {
      empty(`/admin/users/list/${list}.json`, []);
    }
    for (const log of LOGS) {
      empty(`/admin/email-logs/${log}.json`, []);
    }
    empty("/admin/email/templates", { email_templates: [] });
    empty("/admin/logs/staff_action_logs", {
      staff_action_logs: [],
      extras: { user_history_actions: [] },
    });
    empty("/admin/reports", { reports: [] });
    empty("/admin/badges.json", {
      badges: [],
      badge_types: [],
      badge_groupings: [],
      admin_badges: { protected_system_fields: [], triggers: {} },
    });
    empty("/admin/config/colors", { palettes: [], extras: {} });
    empty("/admin/config/customize/components", {
      components: [],
      has_more: false,
      total: 0,
    });
    empty("/admin/config/customize/themes", { themes: [] });
    empty("/admin/config/upcoming-changes", { upcoming_changes: [] });
    empty("/groups.json", { groups: [], extras: { type_filters: [] } });
    empty("/admin/logs/search_logs.json", []);
    empty("/admin/api/keys", { keys: [], total_rows_keys: 0 });
    empty("/admin/whats-new.json", { new_features: [] });
    empty("/admin/version_check.json", {});
    empty("/admin/features/registry.json", {
      adminFeatures: { redirects: [] },
      adminTabSettings: {},
    });
    empty("/admin/config/site_settings.json", { site_settings: [] });
  });
}

function query() {
  const params = new URLSearchParams(currentURL().split("?")[1]);
  params.sort();
  return params.toString();
}

// parity: users.list.opens-clean
// parity: email.logs.opens-clean
// parity: email.templates.opens-clean
// parity: plugins.list.opens-clean
// parity: reports.list.opens-clean
acceptance("Admin - opening a list again, new navigation on", function (needs) {
  needs.settings({ admin_new_navigation: true });
  lists(needs);

  for (const { tab, filters, kept = "" } of LISTS) {
    test(`${tab.join("/")}?${filters}`, async function (assert) {
      const router = this.owner.lookup("service:router");
      const url = adminFeatureUrl(...tab);

      const reopened = [];

      await visit(`${url}?${filters}`);
      await visit("/about");
      router.transitionTo("adminFeatures.item.tab", ...url.split("/").slice(3));
      await settled();
      reopened.push(`${currentURL().split("?")[0]}?${query()}`);

      await visit(`${url}?${filters}`);
      if (find(".admin-feature-item__tab")) {
        await click(".admin-feature-item__tab:not(.active) a");
        await click(`.admin-feature-item__tab[data-tab-id='${tab[1]}'] a`);
        reopened.push(`${currentURL().split("?")[0]}?${query()}`);
      }

      assert.deepEqual(
        reopened,
        reopened.map(() => `${url}?${kept}`),
        "from outside the features, then from another of its tabs"
      );
    });
  }

  for (const [item, tab, filters, kept] of [
    ["users", "all-users", "list=staff&username=sam", ""],
    ["email-logs", "sent", "type=digest", ""],
    ["groups", "all-groups", "filter=team", "filter=team"],
  ]) {
    test(`opening the ${item} feature`, async function (assert) {
      const router = this.owner.lookup("service:router");
      const url = adminFeatureUrl(item, tab);

      for (const elsewhere of ["/about", adminFeatureUrl("branding", "logo")]) {
        await visit(`${url}?${filters}`);
        await visit(elsewhere);
        router.transitionTo(
          "adminFeatures.item",
          ...adminFeatureUrl(item).split("/").slice(3)
        );
        await settled();

        assert.true(currentURL().startsWith(url), currentURL());
        assert.strictEqual(query(), kept, `after ${elsewhere}`);
      }
    });
  }

  // parity: users.list.username.same-page-link
  // parity: logs.search-logs.filter.same-page-link
  // parity: logs.staff-actions.filter.same-page-link
  // parity: api-keys.filter.same-page-link
  for (const [item, tab, filters, endpoint, sent] of [
    [
      "users",
      "all-users",
      "username=sam",
      "/admin/users/list/active.json",
      "filter=sam",
    ],
    [
      "logs-and-screening",
      "search-logs",
      "period=weekly",
      "/admin/logs/search_logs.json",
      "period=weekly",
    ],
    [
      "logs-and-screening",
      "staff-actions",
      "filters=%7B%22acting_user%22%3A%22sam%22%7D",
      "/admin/logs/staff_action_logs",
      "acting_user=sam",
    ],
    ["api-keys", "api-keys", "username=sam", "/admin/api/keys", "username=sam"],
  ]) {
    test(`a link with a filter to the open ${tab} tab filters it`, async function (assert) {
      const url = adminFeatureUrl(item, tab);
      const filtered = () =>
        pretender.handledRequests
          .findLast((request) => request.url.startsWith(endpoint))
          .url.includes(sent);

      await visit(url);
      assert.false(filtered());

      await visit(`${url}?${filters}`);
      assert.true(filtered());
    });
  }

  // parity: watched-words.filter.same-page-link
  test("a link with a search searches the watched words that are open", async function (assert) {
    const url = adminFeatureUrl("watched-words", "block");
    await visit(url);
    await visit(`${url}?filter=li`);

    assert.dom(".d-filter-controls__input").hasValue("li");
  });
});
