import { click, currentURL, settled, visit } from "@ember/test-helpers";
import { test } from "qunit";
import pretender from "discourse/tests/helpers/create-pretender";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";

acceptance("Admin - Lists opened again by a link", function (needs) {
  needs.user({ admin: true, can_see_ip: true, can_check_emails: true });
  needs.pretender((server, helper) => {
    server.get("/admin/api/keys", () =>
      helper.response({ keys: [], total_rows_keys: 0 })
    );
    server.get("/admin/config/upcoming-changes", () =>
      helper.response({ upcoming_changes: [] })
    );
    server.get("/admin/email-logs.json", () => helper.response([]));
    server.get("/admin/email-logs/:type.json", () => helper.response([]));
    server.get("/admin/email/templates", () =>
      helper.response({ email_templates: [] })
    );
    server.get("/admin/logs/search_logs.json", () => helper.response([]));
    server.get("/admin/logs/staff_action_logs", () =>
      helper.response({
        staff_action_logs: [],
        extras: { user_history_actions: [] },
      })
    );
    server.get("/admin/config/colors", () =>
      helper.response({ palettes: [], extras: {} })
    );
    server.get("/admin/config/customize/components", () =>
      helper.response({ components: [], has_more: false, total: 0 })
    );
  });

  async function reopen(context, url) {
    const router = context.owner.lookup("service:router");
    await visit(url);
    const { name, parent, params } = router.currentRoute;
    await visit("/about");
    router.transitionTo(
      name,
      ...Object.values({ ...parent.params, ...params })
    );
    await settled();
    return currentURL();
  }

  // parity: users.list.opens-clean
  // parity: email.logs.opens-clean
  // parity: email.templates.opens-clean
  // parity: plugins.list.opens-clean
  // parity: reports.list.opens-clean
  // parity: badges.list.opens-clean
  // parity: color-palettes.list.opens-clean
  // parity: themes.components.opens-clean
  test("the filter in the URL is gone", async function (assert) {
    for (const url of [
      "/admin/users/list/active?filter=sam&order=created",
      "/admin/email-logs?user=sam",
      "/admin/email/templates?overridden=true",
      "/admin/plugins?filter=chat",
      "/admin/reports?filter=likes",
      "/admin/badges?filter=auto",
      "/admin/config/colors?filter=dark",
      "/admin/config/customize/components?status=used",
    ]) {
      assert.strictEqual(await reopen(this, url), url.split("?")[0]);
    }
  });

  // parity: groups.list.filter.kept
  // parity: logs.search-logs.filter.kept
  // parity: site-texts.filter.kept
  // parity: watched-words.filter.kept
  // parity: upcoming-changes.filter.kept
  // parity: api-keys.filter.kept
  test("the filter in the URL is still there", async function (assert) {
    for (const url of [
      "/admin/groups?filter=team",
      "/admin/logs/search_logs?period=weekly",
      "/admin/customize/site_texts?q=foo",
      "/admin/customize/watched_words/action/block?filter=foo",
      "/admin/config/upcoming-changes?changeNamesFilter=foo",
      "/admin/api/keys?username=sam",
    ]) {
      assert.strictEqual(await reopen(this, url), url);
    }
  });

  // parity: users.list.username.kept
  // parity: upcoming-changes.filters.partly-kept
  // parity: api-keys.audit-filters.opens-clean
  test("only some of the filters are still there", async function (assert) {
    for (const [url, dropped] of [
      ["/admin/users/list/active?username=sam", "filter=foo"],
      ["/admin/config/upcoming-changes?changeNamesFilter=foo", "status=beta"],
      ["/admin/api/keys?username=sam", "created_from=2026-01-01"],
    ]) {
      assert.strictEqual(await reopen(this, `${url}&${dropped}`), url);
    }
  });

  // parity: watched-words.filter.across-actions
  test("a watched words search follows to another action", async function (assert) {
    await visit("/admin/customize/watched_words/action/block?filter=li");
    await click(".nav-stacked .censor a");

    assert.strictEqual(
      currentURL(),
      "/admin/customize/watched_words/action/censor?filter=li"
    );
  });

  // parity: email.logs.tabs.opens-clean
  test("an email log opens unfiltered from another log's tab", async function (assert) {
    await visit("/admin/email-logs?type=digest");
    await click(".d-nav-submenu a[href$='/email-logs/skipped']");
    await click(".d-nav-submenu a[href$='/email-logs']");

    assert.strictEqual(currentURL(), "/admin/email-logs");
  });

  // parity: users.list.username.same-page-link
  // parity: logs.search-logs.filter.same-page-link
  // parity: logs.staff-actions.filter.same-page-link
  // parity: api-keys.filter.same-page-link
  test("a link with a filter filters the list that's open", async function (assert) {
    for (const [url, filter, endpoint, sent] of [
      [
        "/admin/users/list/active",
        "username=sam",
        "/admin/users/list/active.json",
        "filter=sam",
      ],
      [
        "/admin/logs/search_logs",
        "period=weekly",
        "/admin/logs/search_logs.json",
        "period=weekly",
      ],
      [
        "/admin/logs/staff_action_logs",
        "filters=%7B%22acting_user%22%3A%22sam%22%7D",
        "/admin/logs/staff_action_logs",
        "acting_user=sam",
      ],
      ["/admin/api/keys", "username=sam", "/admin/api/keys", "username=sam"],
    ]) {
      const lastRequest = () =>
        pretender.handledRequests.findLast((request) =>
          request.url.startsWith(endpoint)
        ).url;

      await visit(url);
      assert.false(lastRequest().includes(sent), `${url} opens unfiltered`);

      await visit(`${url}?${filter}`);
      assert.true(lastRequest().includes(sent), `${url} is filtered`);
    }
  });

  // parity: watched-words.filter.same-page-link
  test("a link with a search searches the watched words that are open", async function (assert) {
    await visit("/admin/customize/watched_words/action/block");
    await visit("/admin/customize/watched_words/action/block?filter=li");

    assert.dom("input.no-blur").hasValue("li");
  });
});
