import EmberObject from "@ember/object";
import { trackedArray } from "@ember/reactive/collections";
import { click, find, render, settled } from "@ember/test-helpers";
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

  test("a page header takes the actions", async function (assert) {
    const state = new WatchedWordsState(this.owner);
    state.setWords([]);

    await render(
      <template>
        <div class="header"></div>
        <AdminWatchedWordsAction @actionKey="block" @state={{state}} />
      </template>
    );
    assert.dom(".watched-word-controls .btn").exists({ count: 4 });

    this.owner.lookup("service:page-header-actions").slot = find(".header");
    await settled();

    assert.dom(".watched-word-controls").doesNotExist();
    assert.dom(".header .watched-word-test").exists();
    assert.dom(".header .watched-words-uploader").exists();
    await click(".d-page-actions__more");
    assert.dom(".dropdown-menu .download-link").exists();
    assert.dom(".dropdown-menu .clear-all").exists();
  });
});
