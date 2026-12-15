import { click, render } from "@ember/test-helpers";
import { module, test } from "qunit";
import ComposerUserSelector from "discourse/components/composer-user-selector";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import { i18n } from "discourse-i18n";

module("Integration | Component | ComposerUserSelector", function (hooks) {
  setupRenderingTest(hooks);

  test("focuses the recipients chooser when it is the focus target", async function (assert) {
    await render(
      <template><ComposerUserSelector @focusTarget="usernames" /></template>
    );

    assert.dom("#private-message-users .select-kit-header").isFocused();
  });

  test("leaves focus alone for another focus target", async function (assert) {
    await render(
      <template><ComposerUserSelector @focusTarget="title" /></template>
    );

    assert.dom("#private-message-users .select-kit-header").isNotFocused();
  });

  test("leaves focus where the user moves it next with the new select controls", async function (assert) {
    this.siteSettings.enable_new_select_controls = true;

    await render(
      <template>
        <ComposerUserSelector @focusTarget="usernames" />
        <input class="title" />
      </template>
    );

    assert.dom("#private-message-users").isFocused();

    await click("#private-message-users");
    await click(".title");

    assert.dom(".title").isFocused();
  });

  test("suggests nobody before typing with the new select controls", async function (assert) {
    this.siteSettings.enable_new_select_controls = true;

    await render(<template><ComposerUserSelector /></template>);
    await click("#private-message-users");

    assert.dom("[role='option']").doesNotExist();
    assert
      .dom(".d-select__empty")
      .hasText(i18n("select_user.type_to_search_with_groups"));
  });
});
