import { render } from "@ember/test-helpers";
import { module, test } from "qunit";
import lazyHash from "discourse/helpers/lazy-hash";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import SuggestedEditsBanners from "discourse/plugins/discourse-suggested-edits/discourse/connectors/post-article-content/suggested-edits-banners";
import SuggestedEditsBadge from "discourse/plugins/discourse-suggested-edits/discourse/connectors/topic-list-after-title/suggested-edits-badge";

module("Integration | Component | SuggestedEditsBadge", function (hooks) {
  setupRenderingTest(hooks);

  hooks.beforeEach(function () {
    this.siteSettings.suggested_edits_enabled = true;
  });

  test("shows the pending count only when there is one", async function (assert) {
    const pending = { suggested_edit_count: 1 };
    const none = { suggested_edit_count: 0 };

    await render(
      <template>
        <SuggestedEditsBadge @outletArgs={{lazyHash topic=pending}} />
        <SuggestedEditsBadge @outletArgs={{lazyHash topic=none}} />
      </template>
    );

    assert
      .dom(".suggested-edits-badge")
      .exists({ count: 1 })
      .hasText("1")
      .hasAttribute("title", "1 suggested edit");
  });
});

module("Integration | Component | SuggestedEditsBanners", function (hooks) {
  setupRenderingTest(hooks);

  hooks.beforeEach(function () {
    this.siteSettings.suggested_edits_enabled = true;
  });

  test("offers only to withdraw a suggestion that can no longer be edited", async function (assert) {
    const post = {
      post_number: 1,
      can_suggest_edit: false,
      topic: { own_pending_suggested_edit_id: 7 },
    };

    await render(
      <template>
        <SuggestedEditsBanners @outletArgs={{lazyHash post=post}} />
      </template>
    );

    assert
      .dom(".suggested-edits-banner.--own .suggested-edits-banner__action")
      .exists({ count: 1 })
      .hasText("Withdraw");
  });
});
