import { click, fillIn, getRootElement, render } from "@ember/test-helpers";
import { module, test } from "qunit";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import dSelect from "discourse/tests/helpers/d-select-helper";
import { i18n } from "discourse-i18n";
import BoardsColumnSettings from "discourse/plugins/boards/discourse/components/modal/boards-column-settings";
import BoardsFabricators from "discourse/plugins/boards/discourse/lib/fabricators";

const CATEGORY_ID = 12345;
const CATEGORY_NAME = "Unvisited category";

module("Integration | Component | BoardsColumnSettings", function (hooks) {
  setupRenderingTest(hooks);

  test("loads the destination category without writing to frozen form data", async function (assert) {
    this.site.set("lazy_load_categories", true);
    this.owner.lookup("service:modal").containerElement = getRootElement();
    const fabricators = new BoardsFabricators(this.owner);
    this.model = {
      board: fabricators.board(),
      column: fabricators.column(),
    };
    this.model.column.move_to_category_id = CATEGORY_ID;
    pretender.get("/categories/find", () =>
      response({ categories: [{ id: CATEGORY_ID, name: CATEGORY_NAME }] })
    );

    await render(
      <template><BoardsColumnSettings @model={{this.model}} /></template>
    );
    await click(".show-advanced");

    assert
      .dom(".category-chooser .select-kit-header")
      .includesText(CATEGORY_NAME);
  });

  test("with the new select controls, a picked user becomes the assignee", async function (assert) {
    this.siteSettings.assign_enabled = true;
    this.siteSettings.enable_new_select_controls = true;
    this.owner.lookup("service:modal").containerElement = getRootElement();
    pretender.get("/u/search/users", () =>
      response({
        users: [{ username: "bob", name: "Bob", avatar_template: "/a/{size}" }],
      })
    );
    const fabricators = new BoardsFabricators(this.owner);
    this.model = {
      board: fabricators.board(),
      column: fabricators.column(),
    };
    this.model.column.move_to_assigned = "martin";
    const closeModal = () => {};

    await render(
      <template>
        <BoardsColumnSettings
          @closeModal={{closeModal}}
          @model={{this.model}}
        />
      </template>
    );
    await click(".show-advanced");
    const assignee = dSelect(".d-select.email-group-user-chooser");
    assert
      .dom(assignee.element())
      .hasAttribute("data-value", "martin", "the held assignee is shown");

    await assignee.search("bo");
    await assignee.selectByName("bob");
    assert.dom(assignee.element()).hasAttribute("data-value", "bob");
  });

  test("with the new select controls, saves the sort, status and assignment", async function (assert) {
    this.siteSettings.enable_new_select_controls = true;
    this.owner.lookup("service:modal").containerElement = getRootElement();
    const fabricators = new BoardsFabricators(this.owner);
    let saved;
    this.model = {
      board: fabricators.board(),
      column: fabricators.column(),
      onSave: (data) => (saved = data),
    };
    const closeModal = () => {};

    await render(
      <template>
        <BoardsColumnSettings
          @closeModal={{closeModal}}
          @model={{this.model}}
        />
      </template>
    );
    await click(".show-advanced");

    const sort = "[data-name='default_sort'] .d-select";
    const status = "[data-name='move_to_status'] .d-select";
    const assigned = ".boards-assigned-mode";
    assert.dom(".select-kit").doesNotExist();
    assert
      .dSelect(sort)
      .hasLabel(i18n("boards.manage.columns.default_sort_priority"));
    assert
      .dSelect(status)
      .hasLabel(i18n("boards.manage.columns.move_to_status_none"));
    assert
      .dSelect(assigned)
      .hasLabel(i18n("boards.manage.columns.move_to_assigned_none"));
    assert
      .dom(assigned)
      .hasAria("label", i18n("boards.manage.columns.move_to_assigned"));

    await dSelect(sort).select("recency");
    await dSelect(status).select("closed");
    await dSelect(assigned).select("nobody");
    await click(".discourse-boards-column-settings-modal__save");

    assert.strictEqual(saved.default_sort, "recency");
    assert.strictEqual(saved.move_to_status, "closed");
    assert.strictEqual(saved.move_to_assigned, "nobody");

    for (const select of [status, assigned]) {
      await dSelect(select).open();
      await click("[role='option'].--none");
    }
    await click(".discourse-boards-column-settings-modal__save");

    assert.strictEqual(saved.move_to_status, null, "the status stays as it is");
    assert.strictEqual(saved.move_to_assigned, "", "nobody is assigned");
  });

  test("picks the column icon and color from the style menu", async function (assert) {
    this.owner.lookup("service:modal").containerElement = getRootElement();
    const fabricators = new BoardsFabricators(this.owner);
    this.model = { board: fabricators.board(), column: fabricators.column() };
    pretender.get("/svg-sprite/picker-search", () =>
      response({ icons: [{ id: "anchor" }], has_more: false })
    );

    await render(
      <template><BoardsColumnSettings @model={{this.model}} /></template>
    );
    await click(".discourse-boards-column-style-trigger");

    assert
      .dom(".discourse-boards-column-style-content input[name='color']")
      .exists("shows the color field");
    await click(
      ".discourse-boards-column-style-content [data-icon-id='anchor']"
    );
    assert
      .dom(".discourse-boards-column-style-trigger .d-icon-anchor")
      .exists("previews the picked icon");
  });

  test("focuses the name and rejects a blank one", async function (assert) {
    this.owner.lookup("service:modal").containerElement = getRootElement();
    const fabricators = new BoardsFabricators(this.owner);
    this.model = {
      board: fabricators.board(),
      column: null,
      onSave: () => assert.step("saved"),
    };

    await render(
      <template><BoardsColumnSettings @model={{this.model}} /></template>
    );
    assert.dom("input[name='title']").isFocused("focuses the name input");

    await fillIn("input[name='title']", "   ");
    await click(".discourse-boards-column-settings-modal__save");

    assert
      .dom(".form-kit__errors")
      .includesText(
        i18n("boards.manage.columns.column_title_required"),
        "treats a blank name as missing"
      );
    assert.verifySteps([], "does not save");
  });
});
