import { click, fillIn, render } from "@ember/test-helpers";
import { module, test } from "qunit";
import AdminFeatureWatchedWords from "discourse/admin/components/admin-feature-watched-words";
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

    await click(".admin-controls .btn-default");
    assert.dom(".watched-words-list").doesNotExist();
  });
});
