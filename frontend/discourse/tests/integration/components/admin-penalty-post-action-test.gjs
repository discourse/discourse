import { tracked } from "@glimmer/tracking";
import { click, fillIn, render, triggerKeyEvent } from "@ember/test-helpers";
import { module, test } from "qunit";
import AdminPenaltyPostAction from "discourse/admin/components/admin-penalty-post-action";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import dSelect from "discourse/tests/helpers/d-select-helper";
import selectKit from "discourse/tests/helpers/select-kit-helper";
import { i18n } from "discourse-i18n";

module("Integration | Component | AdminPenaltyPostAction", function (hooks) {
  setupRenderingTest(hooks);

  test("reports the action and the edited post", async function (assert) {
    const postAction = tracked("delete");
    const edits = [];
    const readiness = [];
    const changePostAction = (value) => (postAction.value = value);
    const changePostEdit = (value) => edits.push(value);
    const deleteAllPostsReady = (ready) => readiness.push(ready);
    const user = { trust_level: 1, topic_count: 2, post_count: 5 };

    await render(
      <template>
        <div class="d-modal__body">
          <AdminPenaltyPostAction
            @onChangePostAction={{changePostAction}}
            @onChangePostEdit={{changePostEdit}}
            @onDeleteAllPostsReady={{deleteAllPostsReady}}
            @postAction={{postAction.value}}
            @postEdit="original post"
            @user={{user}}
          />
        </div>
      </template>
    );

    assert.dom(".post-editor").doesNotExist();

    await selectKit(".penalty-post-controls .combo-box").expand();
    await selectKit(".penalty-post-controls .combo-box").selectRowByValue(
      "edit"
    );

    assert.strictEqual(postAction.value, "edit", "reports the picked action");
    assert.dom(".post-editor").hasValue("original post");

    await fillIn(".post-editor", "edited post");
    assert.deepEqual(edits, ["edited post"], "reports the edited post");

    await selectKit(".penalty-post-controls .combo-box").expand();
    await selectKit(".penalty-post-controls .combo-box").selectRowByValue(
      "delete_all"
    );
    assert
      .dom(".penalty-post-controls .select-kit-header")
      .isFocused("returns focus to the dropdown for other actions");

    await click(".penalty-post-controls ~ label input[type='checkbox']");

    assert.deepEqual(readiness, [true], "reports the confirmed delete");
  });
});

module(
  "Integration | Component | AdminPenaltyPostAction | with the new select controls",
  function (hooks) {
    setupRenderingTest(hooks);

    const SELECT = ".penalty-post-controls .d-select";

    hooks.beforeEach(function () {
      this.siteSettings.enable_new_select_controls = true;
    });

    test("the post action is a static select named by its label", async function (assert) {
      const user = { trust_level: 1, topic_count: 2, post_count: 5 };
      const noop = () => {};

      await render(
        <template>
          <AdminPenaltyPostAction
            @onChangePostAction={{noop}}
            @postAction="delete"
            @user={{user}}
          />
        </template>
      );

      assert.dom(SELECT).hasAttribute("role", "combobox");
      assert.dom(SELECT).doesNotHaveClass("--typeahead");
      const labelId = document
        .querySelector(SELECT)
        .getAttribute("aria-labelledby");
      assert
        .dom(`#${labelId}`)
        .hasText(
          new DOMParser().parseFromString(
            i18n("admin.user.penalty_post_actions"),
            "text/html"
          ).body.textContent
        );
      assert.dSelect(SELECT).hasValue("delete");

      await dSelect(SELECT).open();
      assert
        .dSelect(SELECT)
        .hasOptions(["delete", "delete_all", "delete_replies", "edit", "none"]);
    });

    test("reports the action and the edited post, and can't be emptied", async function (assert) {
      const postAction = tracked("delete");
      const edits = [];
      const readiness = [];
      const changePostAction = (value) => (postAction.value = value);
      const changePostEdit = (value) => edits.push(value);
      const deleteAllPostsReady = (ready) => readiness.push(ready);
      const user = { trust_level: 1, topic_count: 2, post_count: 5 };

      await render(
        <template>
          <div class="d-modal__body">
            <AdminPenaltyPostAction
              @onChangePostAction={{changePostAction}}
              @onChangePostEdit={{changePostEdit}}
              @onDeleteAllPostsReady={{deleteAllPostsReady}}
              @postAction={{postAction.value}}
              @postEdit="original post"
              @user={{user}}
            />
          </div>
        </template>
      );

      await triggerKeyEvent(SELECT, "keydown", "Backspace");
      await triggerKeyEvent(SELECT, "keydown", "Delete");
      assert.strictEqual(postAction.value, "delete", "keys keep it");

      await dSelect(SELECT).select("edit");
      assert.strictEqual(postAction.value, "edit", "reports the picked action");
      assert.dom(".post-editor").hasValue("original post");

      await fillIn(".post-editor", "edited post");
      assert.deepEqual(edits, ["edited post"], "reports the edited post");

      await dSelect(SELECT).select("delete_all");
      assert
        .dom(SELECT)
        .isFocused("returns focus to the select for other actions");

      await click(".penalty-post-controls ~ label input[type='checkbox']");
      assert.deepEqual(readiness, [true], "reports the confirmed delete");
    });

    test("delete all isn't offered for trust level 2 and above", async function (assert) {
      const user = { trust_level: 2, topic_count: 2, post_count: 5 };
      const noop = () => {};

      await render(
        <template>
          <AdminPenaltyPostAction
            @onChangePostAction={{noop}}
            @postAction="delete"
            @user={{user}}
          />
        </template>
      );

      await dSelect(SELECT).open();
      assert.dSelect(SELECT).hasNoOption("delete_all");
    });
  }
);
