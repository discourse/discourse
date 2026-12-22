import { click, visit } from "@ember/test-helpers";
import { test } from "qunit";
import sinon from "sinon";
import { tabSettings } from "discourse/tests/helpers/admin-ia-helpers";
import pretender from "discourse/tests/helpers/create-pretender";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";
import { i18n } from "discourse-i18n";

const RELEASE_SITE_URL = "https://releases.discourse.org/";
const NEW_FEATURE = {
  id: 1,
  title: "New color palettes",
  description: "New light and dark color palettes.",
  created_at: "2021-01-18T19:59:29.666Z",
};

acceptance("Admin - What's New", function (needs) {
  needs.user();

  needs.pretender((server, helper) => {
    server.get("/admin/whats-new.json", () => {
      return helper.response(500, {
        errors: ["Internal Server Error"],
      });
    });
  });

  // parity: whats-new.feed-error-loading-fails
  test("it shows a feed error when loading fails", async function (assert) {
    await visit("/admin/whats-new");

    assert.dom(".admin-config-area-empty-list").exists();
    assert
      .dom(`.admin-config-area-empty-list a[href="${RELEASE_SITE_URL}"]`)
      .exists();
  });
});

acceptance("Admin - What's New - anchors and scroll", function (needs) {
  let requests;

  needs.user();
  needs.hooks.beforeEach(() => (requests = []));

  needs.pretender((server, helper) => {
    server.get("/admin/whats-new.json", (request) => {
      requests.push(request.queryParams.force_refresh);
      return helper.response({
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
        release_notes_link: RELEASE_SITE_URL,
      });
    });
  });

  // parity: whats-new.each-item-has-id-anchor
  test("each item has an id anchor", async function (assert) {
    await visit("/admin/whats-new");

    assert
      .dom("#new-color-palettes")
      .exists("regular items are anchored by their dasherized title");
    assert
      .dom("#upcoming-change-enable_new_editor")
      .exists("upcoming change items are anchored by their setting name");
  });

  // parity: whats-new.scrolls-targeted-upcoming-change
  test("scrolls to the targeted upcoming change", async function (assert) {
    const scrollIntoView = sinon.stub(HTMLElement.prototype, "scrollIntoView");

    await visit("/admin/whats-new?scrollTo=enable_new_editor");

    assert.true(
      scrollIntoView
        .getCalls()
        .some(
          (call) => call.thisValue.id === "upcoming-change-enable_new_editor"
        ),
      "scrolls the targeted change into view"
    );
  });

  // parity: whats-new.check-for-updates
  test("checking for updates skips the cached list", async function (assert) {
    await visit("/admin/whats-new");
    assert.strictEqual(requests.at(-1), "false");

    await click(".d-page-header__actions .btn-primary");
    assert.strictEqual(requests.at(-1), "true");
    assert.dom("#new-color-palettes").exists();
  });
});

acceptance("Admin - What's New - version", function (needs) {
  needs.user();
  needs.pretender((server, helper) => {
    server.get("/admin/whats-new.json", () =>
      helper.response({ new_features: [NEW_FEATURE] })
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
  });

  test("today's page doesn't show the version", async function (assert) {
    await visit("/admin/whats-new");

    assert.dom(".admin-whats-new-version").doesNotExist();
    assert.dom(".admin-new-feature-item").exists();
    assert.false(
      pretender.handledRequests.some((request) =>
        request.url.startsWith("/admin/version_check")
      ),
      "doesn't check the version"
    );
  });
});

acceptance("Admin - What's New - version, new navigation on", function (needs) {
  needs.user();
  needs.settings({ admin_new_navigation: true });
  needs.pretender((server, helper) => {
    server.get("/admin/features/registry.json", () =>
      helper.response({
        adminFeatures: { redirects: [] },
        adminTabSettings: tabSettings(),
      })
    );
    server.get("/admin/whats-new.json", () =>
      helper.response({ new_features: [NEW_FEATURE] })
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
  });

  test("leads with the installed version and its state", async function (assert) {
    await visit("/admin/whats-new");

    assert.dom(".admin-whats-new-version .db-system__value").hasText("3.6.0");
    assert.dom(".admin-whats-new-version .db-system__footer.--warning").hasText(
      i18n("admin.dashboard.sections.system.update_available", {
        version: "3.7.0",
      })
    );
    assert
      .dom(".admin-whats-new-version .admin-version-status__updated")
      .exists();
    assert
      .dom(".admin-new-feature-item")
      .exists("What's new still lists the features");
  });
});
