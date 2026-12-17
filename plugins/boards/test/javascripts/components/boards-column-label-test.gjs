import { render } from "@ember/test-helpers";
import { module, test } from "qunit";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import BoardsColumnLabel from "discourse/plugins/boards/discourse/components/boards-column-label";

module("Integration | Component | BoardsColumnLabel", function (hooks) {
  setupRenderingTest(hooks);

  test("shows the column's icon before its title", async function (assert) {
    await render(
      <template>
        <BoardsColumnLabel @color="0088cc" @icon="inbox" @title="Backlog" />
      </template>
    );

    assert
      .dom(".discourse-boards-column-label__status .d-icon-inbox")
      .exists("the column icon is shown");
    assert
      .dom(".discourse-boards-column-label__title")
      .hasText("Backlog", "the title is shown");
  });

  test("falls back to the board icon", async function (assert) {
    await render(
      <template>
        <BoardsColumnLabel @color="0088cc" @title="Backlog" />
      </template>
    );

    assert
      .dom(".discourse-boards-column-label__status .d-icon-table-columns")
      .exists("the board icon stands in");
  });

  test("passes the column color to the label", async function (assert) {
    await render(
      <template>
        <BoardsColumnLabel @color="0088cc" @title="Backlog" />
      </template>
    );

    assert
      .dom(".discourse-boards-column-label")
      .hasAttribute(
        "style",
        /--discourse-boards-column-color: #0088cc/,
        "the icon is tinted with the column color"
      );
  });
});
