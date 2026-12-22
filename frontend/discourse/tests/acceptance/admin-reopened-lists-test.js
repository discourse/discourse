import { currentURL, settled, visit } from "@ember/test-helpers";
import { test } from "qunit";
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
  test("the filter in the URL is gone", async function (assert) {
    for (const url of [
      "/admin/users/list/active?filter=sam&order=created",
      "/admin/email-logs?user=sam",
      "/admin/email/templates?overridden=true",
      "/admin/plugins?filter=chat",
      "/admin/reports?filter=likes",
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
});
