import { click, currentURL, visit } from "@ember/test-helpers";
import { test } from "qunit";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";

function emoji(needs) {
  needs.pretender((server, helper) => {
    server.get("/admin/config/emoji.json", () =>
      helper.response([
        {
          name: "partyblob",
          url: "/images/emoji/twitter/partyblob.png",
          group: "fun",
          created_by: "admin",
        },
      ])
    );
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
    server.get("/admin/config/site_settings.json", () =>
      helper.response({ site_settings: [] })
    );
  });
}

function crumbs() {
  return [
    ...document.querySelectorAll(
      ".admin-detail-page__breadcrumbs .d-breadcrumbs__item"
    ),
  ].map((item) => item.textContent.trim());
}

acceptance("Admin - Emoji feature, new navigation off", function (needs) {
  needs.user({ admin: true });
  emoji(needs);

  test("the emoji pages stay at today's URLs", async function (assert) {
    await visit("/admin/config/emoji");

    assert.dom(".admin-feature-tab").doesNotExist();

    await click(".admin-emoji__import");

    assert.strictEqual(currentURL(), "/admin/config/emoji/import");
    assert.dom(".admin-detail-page__breadcrumbs").doesNotExist();

    await click(".back-button");

    assert.strictEqual(currentURL(), "/admin/config/emoji");
  });

  test("the pages under the feature tab are not found", async function (assert) {
    await visit("/admin/features/community/emoji-and-reactions/emoji/new");

    assert.dom(".page-not-found").exists();
    assert.dom(".admin-emoji-form").doesNotExist();
  });
});

acceptance(
  "Admin - Emoji feature, detail pages under the tab",
  function (needs) {
    needs.user({ admin: true });
    needs.settings({ admin_new_navigation: true });
    emoji(needs);

    test("the Emoji tab lists the custom emoji", async function (assert) {
      await visit("/admin/features/community/emoji-and-reactions/emoji");

      assert.dom(".admin-feature-tab .admin-emoji__import").exists();
      assert.dom(".admin-feature-tab__page").doesNotExist();
    });

    test("adding an emoji opens under the tab", async function (assert) {
      await visit("/admin/features/community/emoji-and-reactions/emoji");
      await click(".admin-emoji__add");

      assert.strictEqual(
        currentURL(),
        "/admin/features/community/emoji-and-reactions/emoji/new"
      );
      assert.dom(".admin-emoji-form").exists();
      assert.deepEqual(
        crumbs(),
        ["Admin", "Community", "Emoji & reactions", "Emoji"],
        "the feature's trail leads to the tab"
      );

      await click(".back-button");

      assert.strictEqual(
        currentURL(),
        "/admin/features/community/emoji-and-reactions/emoji",
        "back is the tab"
      );
    });

    test("the empty list's call to action opens under the tab", async function (assert) {
      pretender.get("/admin/config/emoji.json", () => response([]));

      await visit("/admin/features/community/emoji-and-reactions/emoji");
      await click(".admin-emoji__add-emoji");

      assert.strictEqual(
        currentURL(),
        "/admin/features/community/emoji-and-reactions/emoji/new"
      );
    });

    test("importing opens under the tab and back returns to it", async function (assert) {
      await visit("/admin/features/community/emoji-and-reactions/emoji");
      await click(".admin-emoji__import");

      assert.strictEqual(
        currentURL(),
        "/admin/features/community/emoji-and-reactions/emoji/import"
      );

      await click(".back-button");

      assert.strictEqual(
        currentURL(),
        "/admin/features/community/emoji-and-reactions/emoji"
      );
    });

    test("today's URLs open the pages under the tab", async function (assert) {
      await visit("/admin/config/emoji/new");

      assert.strictEqual(
        currentURL(),
        "/admin/features/community/emoji-and-reactions/emoji/new"
      );
      assert.dom(".admin-detail-page__breadcrumbs").exists();
      assert.dom(".admin-emoji-form").exists();
    });
  }
);
