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

    await fillIn(".admin-controls input[type=text]", "li");
    assert.dom(".watched-words-block .watched-word").exists({ count: 1 });

    await click(".admin-controls .filter-input-clear-btn");
    assert.dom(".watched-words-list").doesNotExist();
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
    assert.dom(".admin-controls input[type=text]").hasValue("li");
    assert.dom(".watched-words-block .watched-word").exists({ count: 1 });

    await click(".admin-controls .filter-input-clear-btn");
    assert.strictEqual(params.values.filter, null);
  });
});
