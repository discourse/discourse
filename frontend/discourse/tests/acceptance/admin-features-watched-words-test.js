import { click, currentURL, fillIn, visit } from "@ember/test-helpers";
import { test } from "qunit";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";

const TAB = "/admin/features/moderation/watched-words";
const FILTER = ".admin-feature-tab .admin-feature-watched-words__filter";

function registry(needs) {
  needs.pretender((server, helper) => {
    server.get("/admin/features/registry.json", () =>
      helper.response({
        adminFeatures: { features: [], tabs: [], redirects: [] },
        adminTabSettings: {},
      })
    );
  });
}

acceptance(
  "Admin - Watched words feature, new navigation off",
  function (needs) {
    needs.user({ admin: true });
    registry(needs);

    test("today's watched words page stays", async function (assert) {
      await visit("/admin/customize/watched_words/action/block?filter=li");

      assert.strictEqual(
        currentURL(),
        "/admin/customize/watched_words/action/block?filter=li"
      );
      assert.dom(".watched-words-block .watched-word").exists({ count: 1 });
      assert.dom(".admin-feature-tab").doesNotExist();
    });
  }
);

acceptance(
  "Admin - Watched words feature, new navigation on",
  function (needs) {
    needs.user({ admin: true });
    needs.settings({ admin_new_navigation: true });
    registry(needs);

    test("a watched words tab shows its action's words in place", async function (assert) {
      await visit(`${TAB}/block`);

      assert.strictEqual(currentURL(), `${TAB}/block`);
      assert.dom(".admin-feature-tab__page").doesNotExist();
      assert
        .dom(".admin-feature-tab[data-tab-id='block'] .watched-word-form")
        .exists();
      assert.dom(".watched-words-list").doesNotExist();

      await fillIn(FILTER, "li");

      assert.strictEqual(currentURL(), `${TAB}/block?filter=li`);
      assert.dom(".watched-words-block .watched-word").exists({ count: 1 });

      await click(".admin-feature-tab .filter-input-clear-btn");

      assert.strictEqual(currentURL(), `${TAB}/block`);
      assert.dom(".watched-words-list").doesNotExist();
    });

    test("the tab URL's filter is read", async function (assert) {
      await visit(`${TAB}/require-approval?filter=cou`);

      assert.dom(FILTER).hasValue("cou");
      assert
        .dom(".watched-words-require_approval .watched-word")
        .exists({ count: 1 })
        .includesText("coupon");
    });

    test("today's watched words URLs open the tabs with their filter", async function (assert) {
      await visit("/admin/customize/watched_words/action/block?filter=li");

      assert.strictEqual(currentURL(), `${TAB}/block?filter=li`);
      assert.dom(".watched-words-block .watched-word").exists({ count: 1 });

      await visit("/admin/customize/watched_words/action/require_approval");

      assert.strictEqual(currentURL(), `${TAB}/require-approval`);
      assert
        .dom(
          ".admin-feature-tab[data-tab-id='require-approval'] .watched-word-form"
        )
        .exists();
    });
  }
);
