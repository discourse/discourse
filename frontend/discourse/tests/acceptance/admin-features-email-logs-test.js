import { currentURL, visit } from "@ember/test-helpers";
import { test } from "qunit";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";

const FEATURE = "/admin/features/advanced/email-logs";
const SENT_ROW = "[data-test-email-log-row-id='7'] .sent-email-address";

function emailLogs(needs) {
  needs.pretender((server, helper) => {
    server.get("/admin/email-logs/sent.json", () =>
      helper.response([
        { id: 7, to_address: "a@example.com", email_type: "digest" },
      ])
    );
    for (const status of ["skipped", "bounced", "received", "rejected"]) {
      server.get(`/admin/email-logs/${status}.json`, () => helper.response([]));
    }
    server.get("/admin/features/registry.json", () =>
      helper.response({
        adminFeatures: { features: [], tabs: [], redirects: [] },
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
  emailLogs(needs);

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

  test("today's email logs URLs open the tabs", async function (assert) {
    await visit("/admin/email-logs");

    assert.strictEqual(currentURL(), `${FEATURE}/sent`);
    assert.dom(`.admin-feature-tab ${SENT_ROW}`).exists();

    await visit("/admin/email-logs/rejected");

    assert.strictEqual(currentURL(), `${FEATURE}/rejected`);
    assert.dom(".admin-feature-tab .email-list").exists();
  });
});
