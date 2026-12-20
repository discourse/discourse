import { click, currentURL, visit } from "@ember/test-helpers";
import { test } from "qunit";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";
import selectKit from "discourse/tests/helpers/select-kit-helper";

const SETTINGS_TAB = "/admin/features/moderation/review/settings";
const EMBED = ".admin-feature-tab__page-embed";

function review(needs) {
  let requestBody;

  needs.hooks.beforeEach(() => {
    requestBody = null;
  });
  needs.pretender((server, helper) => {
    server.put("/review/settings", (request) => {
      requestBody = decodeURIComponent(request.requestBody);
      return helper.response({});
    });
    server.get("/permalink-check.json", () =>
      helper.response({
        found: false,
        html: "<div class='page-not-found'>not found</div>",
      })
    );
    server.get("/admin/features/registry.json", () =>
      helper.response({
        adminFeatures: { features: [], tabs: [], redirects: [] },
        adminTabSettings: {},
      })
    );
  });

  return () => requestBody;
}

acceptance("Admin - Review feature, new navigation off", function (needs) {
  needs.user({ admin: true });
  review(needs);

  test("review settings stay at /review/settings, and the tab is not found", async function (assert) {
    await visit("/review/settings");

    assert.strictEqual(currentURL(), "/review/settings");
    assert.dom(".reviewable-settings").exists();
    assert.dom(".admin-feature-tab").doesNotExist();

    await visit(SETTINGS_TAB);

    assert.dom(".page-not-found").exists();
    assert.dom(".reviewable-settings").doesNotExist();
  });
});

acceptance("Admin - Review feature, new navigation on", function (needs) {
  needs.user({ admin: true });
  needs.settings({ admin_new_navigation: true });
  const requestBody = review(needs);

  test("the Settings tab shows today's priorities in place", async function (assert) {
    await visit(SETTINGS_TAB);

    assert.strictEqual(currentURL(), SETTINGS_TAB);
    assert
      .dom(`${EMBED} .reviewable-score-type:nth-of-type(1) .title`)
      .hasText("Off-Topic");
    assert.dom(".admin-feature-tab__legacy").doesNotExist();

    const priority = selectKit(
      ".reviewable-score-type:nth-of-type(1) .combo-box"
    );
    await priority.expand();
    await priority.selectRowByValue(10);
    await click(".save-settings");

    assert.dom(`${EMBED} .reviewable-settings .saved`).exists();
    assert.strictEqual(
      requestBody(),
      "reviewable_priorities[3]=10&reviewable_priorities[4]=5"
    );
  });

  test("/review/settings and the review nav's Settings link open the tab", async function (assert) {
    await visit("/review/settings");

    assert.strictEqual(currentURL(), SETTINGS_TAB);
    assert.dom(`${EMBED} .reviewable-settings`).exists();

    await visit("/review");
    await click(".reviewable-title a[href='/review/settings']");

    assert.strictEqual(currentURL(), SETTINGS_TAB);
  });

  test("the Queue tab still opens /review", async function (assert) {
    await visit("/admin/features/moderation/review/queue");

    assert.strictEqual(currentURL(), "/review");
  });
});
