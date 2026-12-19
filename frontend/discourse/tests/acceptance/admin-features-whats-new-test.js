import { click, currentURL, visit } from "@ember/test-helpers";
import { test } from "qunit";
import sinon from "sinon";
import pretender from "discourse/tests/helpers/create-pretender";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";

const TAB = "/admin/features/site/updates/what-s-new";

function whatsNew(needs) {
  needs.pretender((server, helper) => {
    server.get("/admin/whats-new.json", () =>
      helper.response({
        new_features: [
          {
            id: 1,
            title: "New color palettes",
            description: "New light and dark color palettes.",
            created_at: "2021-01-18T19:59:29.666Z",
          },
          {
            id: 2,
            title: "Enable new editor",
            description: "The new rich text editor.",
            upcoming_change_setting_name: "enable_new_editor",
            created_at: "2021-02-18T19:59:29.666Z",
          },
        ],
      })
    );
    server.get("/admin/version_check.json", () =>
      helper.response({
        installed_version: "3.6.0",
        latest_version: "3.7.0",
        missing_versions_count: 1,
        updated_at: "2026-12-18T10:00:00Z",
        discourse_updated_at: "2026-12-01T10:00:00Z",
      })
    );
    server.get("/admin/features/registry.json", () =>
      helper.response({
        adminFeatures: { features: [], tabs: [], redirects: [] },
        adminTabSettings: {},
      })
    );
  });
}

function featureRequests() {
  return pretender.handledRequests.filter((request) =>
    request.url.startsWith("/admin/whats-new.json")
  );
}

acceptance("Admin - What's new feature, new navigation off", function (needs) {
  needs.user({ admin: true });
  whatsNew(needs);

  test("today's What's new page stays", async function (assert) {
    await visit("/admin/whats-new");

    assert.strictEqual(currentURL(), "/admin/whats-new");
    assert.dom(".admin-new-feature-item").exists({ count: 2 });
    assert.dom(".admin-feature-tab").doesNotExist();
  });
});

acceptance("Admin - What's new feature, new navigation on", function (needs) {
  needs.user({ admin: true, has_unseen_features: true });
  needs.settings({ admin_new_navigation: true });
  whatsNew(needs);

  test("the What's new tab shows the version and the features in place", async function (assert) {
    await visit(TAB);

    assert.strictEqual(currentURL(), TAB);
    assert.dom(".admin-feature-tab__page").doesNotExist();
    assert
      .dom(
        ".admin-feature-tab[data-tab-id='what-s-new'] .admin-whats-new-version .db-system__value"
      )
      .hasText("3.6.0");
    assert
      .dom(
        ".admin-feature-tab[data-tab-id='what-s-new'] .admin-new-feature-item"
      )
      .exists({ count: 2 });
    assert.false(
      this.container.lookup("service:current-user").has_unseen_features,
      "marks the features seen"
    );
  });

  test("Check for updates reloads the features", async function (assert) {
    await visit(TAB);
    const before = featureRequests().length;

    await click(".admin-feature-tab .d-page-subheader .btn-primary");

    assert.strictEqual(featureRequests().length, before + 1);
    assert.true(
      featureRequests().at(-1).url.includes("force_refresh=true"),
      "forces a refresh"
    );
  });

  test("today's URL opens the tab, still scrolling to the targeted change", async function (assert) {
    const scrollIntoView = sinon.stub(HTMLElement.prototype, "scrollIntoView");

    await visit("/admin/whats-new?scrollTo=enable_new_editor");

    assert.strictEqual(currentURL(), `${TAB}?scrollTo=enable_new_editor`);
    assert.true(
      scrollIntoView
        .getCalls()
        .some(
          (call) => call.thisValue.id === "upcoming-change-enable_new_editor"
        ),
      "scrolls the targeted change into view"
    );
  });
});

acceptance(
  "Admin - What's new feature, new navigation on, moderator",
  function (needs) {
    needs.user({ admin: false, moderator: true });
    needs.settings({ admin_new_navigation: true });
    whatsNew(needs);

    test("the tab shows the features in place, and today's URL stays", async function (assert) {
      await visit(TAB);

      assert.dom(".admin-feature-tab .admin-new-feature-item").exists();

      await visit("/admin/whats-new");

      assert.strictEqual(currentURL(), "/admin/whats-new");
    });
  }
);
