import { click, fillIn, render } from "@ember/test-helpers";
import { module, test } from "qunit";
import AdminFeatureWatchedWords from "discourse/admin/components/admin-feature-watched-words";
import { TabQueryParams } from "discourse/tests/helpers/admin-ia-helpers";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";

module("Integration | Component | AdminFeatureWatchedWords", function (hooks) {
  setupRenderingTest(hooks);

  test("shows today's words for one action and filters them", async function (assert) {
    await render(
      <template><AdminFeatureWatchedWords @actionKey="block" /></template>
    );
    assert.dom(".watched-word-form").exists();
    assert.dom(".watched-words-list").doesNotExist();

    await fillIn(
      ".admin-feature-watched-words .admin-nav-filter input[type=text]",
      "li"
    );
    assert.dom(".watched-words-block .watched-word").exists({ count: 1 });

    await click(".admin-feature-watched-words .filter-input-clear-btn");
    assert.dom(".watched-words-list").doesNotExist();
  });

  test("the action's tools are the subheader's actions", async function (assert) {
    await render(
      <template><AdminFeatureWatchedWords @actionKey="block" /></template>
    );

    assert.dom(".d-page-subheader__actions .watched-words-uploader").exists();
    assert.dom(".d-page-subheader__actions .watched-word-test").exists();

    await click(".d-page-actions__more");
    assert
      .dom(".dropdown-menu .download-link")
      .hasAttribute(
        "href",
        "/admin/customize/watched_words/action/block/download"
      );
    assert.dom(".dropdown-menu .clear-all").exists();
  });

  test("keeps the search filter in the tab's query params", async function (assert) {
    const params = new TabQueryParams({ filter: "li" });

    await render(
      <template>
        <AdminFeatureWatchedWords
          @actionKey="block"
          @onChangeQueryParams={{params.change}}
          @queryParams={{params.values}}
        />
      </template>
    );
    assert
      .dom(".admin-feature-watched-words .admin-nav-filter input[type=text]")
      .hasValue("li");
    assert.dom(".watched-words-block .watched-word").exists({ count: 1 });

    await click(".admin-feature-watched-words .filter-input-clear-btn");
    assert.strictEqual(params.values.filter, null);
  });
});
