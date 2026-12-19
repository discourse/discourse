import EmberObject from "@ember/object";
import { trackedArray } from "@ember/reactive/collections";
import { click, render } from "@ember/test-helpers";
import { module, test } from "qunit";
import AdminWatchedWordsAction from "discourse/admin/components/admin-watched-words-action";
import WatchedWordsState from "discourse/admin/lib/watched-words-state";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";

module("Integration | Component | AdminWatchedWordsAction", function (hooks) {
  setupRenderingTest(hooks);

  test("shows the action's words once asked", async function (assert) {
    const state = new WatchedWordsState(this.owner);
    state.setWords([
      EmberObject.create({
        nameKey: "block",
        name: "Block",
        words: trackedArray([
          { id: 1, word: "anise", action: "block" },
          { id: 2, word: "fennel", action: "block" },
        ]),
      }),
    ]);

    await render(
      <template>
        <AdminWatchedWordsAction @actionKey="block" @state={{state}} />
      </template>
    );
    assert.dom(".watched-words-list").doesNotExist();

    await click(".show-words-checkbox input");

    assert.dom(".watched-words-block .watched-word-box").exists({ count: 2 });
  });
});
