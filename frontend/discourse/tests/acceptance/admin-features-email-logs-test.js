import { click, currentURL, fillIn, visit } from "@ember/test-helpers";
import { test } from "qunit";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";

const FEATURE = "/admin/features/advanced/email-logs";
const SEARCH = ".admin-feature-tab .d-filter-controls__input";
const SENT_ROW = "[data-test-email-log-row-id='7'] .sent-email-address";

function emailLogs(needs, requests = []) {
  needs.pretender((server, helper) => {
    server.get("/admin/email-logs/sent.json", ({ queryParams }) => {
      requests.push(queryParams);
      return helper.response([
        { id: 7, to_address: "a@example.com", email_type: "digest" },
      ]);
    });
    for (const status of ["skipped", "bounced", "received", "rejected"]) {
      server.get(`/admin/email-logs/${status}.json`, () => helper.response([]));
    }
    server.get("/admin/features/registry.json", () =>
      helper.response({
        adminFeatures: { redirects: [] },
        adminTabSettings: {},
      })
    );
  });
}

acceptance("Admin - Email logs feature, new navigation off", function (needs) {
  needs.user({ admin: true });
  emailLogs(needs);

  test("today's email logs pages stay", async function (assert) {
    await visit("/admin/email-logs");

    assert.strictEqual(currentURL(), "/admin/email-logs");
    assert.dom(SENT_ROW).hasText("a@example.com");
    assert.dom(".email-list .filters input").exists({ count: 4 });
    assert.dom(".d-filter-controls").doesNotExist();
    assert.dom(".admin-feature-tab").doesNotExist();

    await visit("/admin/email-logs/bounced");

    assert.strictEqual(currentURL(), "/admin/email-logs/bounced");
    assert.dom(".email-list").exists();
    assert.dom(".admin-feature-tab").doesNotExist();
  });
});

acceptance("Admin - Email logs feature, new navigation on", function (needs) {
  needs.user({ admin: true });
  needs.settings({ admin_new_navigation: true });
  const requests = [];
  emailLogs(needs, requests);

  test("each tab shows its log in place", async function (assert) {
    await visit(FEATURE);

    assert.strictEqual(currentURL(), `${FEATURE}/sent`);
    assert
      .dom(`.admin-feature-tab[data-tab-id='sent'] ${SENT_ROW}`)
      .hasText("a@example.com");
    assert.dom(".admin-feature-tab__page").doesNotExist();

    for (const tab of ["skipped", "bounced", "received", "rejected"]) {
      await visit(`${FEATURE}/${tab}`);

      assert
        .dom(`.admin-feature-tab[data-tab-id='${tab}'] .email-list`)
        .exists(tab);
      assert.dom(".admin-feature-tab__page").doesNotExist(tab);
    }
  });

  // parity: email.logs.filter
  test("one search covers every field, also for links with a field of their own", async function (assert) {
    await visit("/admin/email-logs?address=a%40example.com");

    assert.dom(SEARCH).hasValue("a@example.com");
    assert.dom(".email-list .filters").doesNotExist();
    assert.strictEqual(requests.at(-1).filter, "a@example.com");
    assert.strictEqual(requests.at(-1).address, undefined);

    await fillIn(SEARCH, " digest ");
    assert.strictEqual(requests.at(-1).filter, "digest");
    assert.strictEqual(currentURL(), `${FEATURE}/sent?filter=digest`);

    await click(".admin-feature-tab .d-filter-controls__reset");
    assert.dom(SEARCH).hasValue("");
    assert.strictEqual(requests.at(-1).filter, undefined);
    assert.strictEqual(currentURL(), `${FEATURE}/sent`);
  });

  test("today's email logs URLs open the tabs", async function (assert) {
    await visit("/admin/email-logs");

    assert.strictEqual(currentURL(), `${FEATURE}/sent`);
    assert.dom(`.admin-feature-tab ${SENT_ROW}`).exists();

    await visit("/admin/email-logs/rejected");

    assert.strictEqual(currentURL(), `${FEATURE}/rejected`);
    assert.dom(".admin-feature-tab .email-list").exists();
  });
});
