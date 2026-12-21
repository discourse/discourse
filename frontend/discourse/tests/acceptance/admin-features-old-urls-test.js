import { currentURL, visit } from "@ember/test-helpers";
import { test } from "qunit";
import { AUTO_GROUPS } from "discourse/lib/constants";
import {
  adminFeatureUrl,
  setupTabSettings,
  stubAdminFeatureRequests,
} from "discourse/tests/helpers/admin-ia-helpers";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";

acceptance("Admin - features: today's and older URLs", function (needs) {
  needs.user({ admin: true, visibleGroups: [AUTO_GROUPS.admins] });
  setupTabSettings(needs.hooks);
  needs.settings({ enable_command_center: false, navigation_menu: "sidebar" });
  needs.pretender(stubAdminFeatureRequests);

  test("today's page for an embedded tab opens inside the tab", async function (assert) {
    await visit("/admin/api/keys");

    assert.strictEqual(currentURL(), adminFeatureUrl("api-keys", "api-keys"));
  });

  test("today's list URLs open their feature tabs", async function (assert) {
    pretender.get("/admin/problem_checks.json", () => response([]));

    await visit("/admin/problem-checks");
    assert.strictEqual(
      currentURL(),
      adminFeatureUrl("problem-checks", "checks")
    );

    await visit("/admin/badges");
    assert.strictEqual(currentURL(), adminFeatureUrl("badges", "badges"));
  });

  test("today's email logs URL keeps its filters in the tab", async function (assert) {
    pretender.get("/admin/email-logs/sent.json", (request) => {
      assert.step(request.queryParams.address);
      return response([]);
    });

    await visit("/admin/email-logs?address=sam%40example.com");

    assert.verifySteps(["sam@example.com"]);
  });

  test("an admin URL no page answers is not found", async function (assert) {
    await visit("/admin/no-such-page");

    assert.strictEqual(currentURL(), "/admin/no-such-page");
    assert.dom(".admin-feature-item").doesNotExist();
  });

  test("a feature that moved section keeps its old URLs", async function (assert) {
    await visit("/admin/features/recognition/badges/settings?filter=x");

    assert.strictEqual(
      currentURL(),
      `${adminFeatureUrl("badges", "settings")}?filter=x`
    );
  });

  test("feature URLs with their section, from before it was dropped, still open", async function (assert) {
    await visit("/admin/features/members/badges");
    assert.strictEqual(currentURL(), adminFeatureUrl("badges", "badges"));

    await visit("/admin/features/members/badges/settings?filter=x");
    assert.strictEqual(
      currentURL(),
      `${adminFeatureUrl("badges", "settings")}?filter=x`
    );

    await visit(adminFeatureUrl("members"));
    assert.strictEqual(currentURL(), adminFeatureUrl("members"), "its page");
  });
});
