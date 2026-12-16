import { findAll, render } from "@ember/test-helpers";
import { module, test } from "qunit";
import loadAccessibleName from "discourse/lib/load-accessible-name";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import { DSelect } from "discourse/tests/helpers/ui-kit/select/d-select-helper";
import DSelectPermission from "discourse/ui-kit/select/recipes/permissions/d-select-permission";
import { selectOption } from "discourse/ui-kit/select/select-engine";
import { i18n } from "discourse-i18n";

const PERMISSIONS = [
  { id: "view", name: "Viewer", description: "Can view content" },
  { id: "edit", name: "Editor", description: "Can edit content" },
];

/** The listed rows in order: option values, with `|` for each divider. */
function listedRows() {
  return findAll(".d-select__option, .d-select__divider").map((row) =>
    row.classList.contains("d-select__divider") ? "|" : row.dataset.value
  );
}

/** The texts an element's `aria-describedby` points at, in order. */
function descriptions(element) {
  return (element.getAttribute("aria-describedby") ?? "")
    .split(/\s+/)
    .filter(Boolean)
    .map((id) => document.getElementById(id)?.textContent.trim());
}

module(
  "Integration | ui-kit | select | recipes | DSelectPermission",
  function (hooks) {
    setupRenderingTest(hooks);

    test("lists the permissions with their descriptions and shows the held one", async function (assert) {
      await render(
        <template>
          <DSelectPermission @options={{PERMISSIONS}} @value="edit" />
        </template>
      );

      const select = new DSelect();
      assert.dom(select.combobox()).includesText("Editor");

      await select.open();

      assert.deepEqual(listedRows(), ["view", "edit"]);
      assert.dSelect(select).hasOptionDescription("view", "Can view content");
      assert.dSelect(select).hasSelectedOption("edit");
    });

    test("emits the picked permission's id", async function (assert) {
      const emitted = [];
      const onChange = (permission) => emitted.push(permission);

      await render(
        <template>
          <DSelectPermission
            @onChange={{onChange}}
            @options={{PERMISSIONS}}
            @value="edit"
          />
        </template>
      );
      await new DSelect().select("view");

      assert.deepEqual(emitted, ["view"]);
    });

    test("offers Remove only with @onRemove, after a divider", async function (assert) {
      await render(
        <template><DSelectPermission @options={{PERMISSIONS}} /></template>
      );
      await new DSelect().open();

      assert.deepEqual(listedRows(), ["view", "edit"], "no Remove without it");
    });

    test("Remove runs @onRemove instead of picking, and closes the list", async function (assert) {
      const emitted = [];
      let removed = 0;
      const onChange = (permission) => emitted.push(permission);
      const onRemove = () => removed++;

      await render(
        <template>
          <DSelectPermission
            @onChange={{onChange}}
            @onRemove={{onRemove}}
            @options={{PERMISSIONS}}
            @value="view"
          />
        </template>
      );
      const select = new DSelect();
      await select.open();

      assert.deepEqual(listedRows(), ["view", "edit", "|", "remove"]);
      assert
        .dom(select.optionElement("remove"))
        .includesText(i18n("access_control.manage.access_permission_remove"));
      assert
        .dSelect(select)
        .hasOptionDescription(
          "remove",
          i18n("access_control.manage.access_permission_remove_description")
        );

      await select.select("remove");

      assert.strictEqual(removed, 1, "removes once");
      assert.deepEqual(emitted, [], "picks nothing");
      assert.dSelect(select).isClosed("the list closes");
    });

    test("Remove is named by its label and described once", async function (assert) {
      const accessibleName = await loadAccessibleName();
      const onRemove = () => {};

      await render(
        <template>
          <DSelectPermission @onRemove={{onRemove}} @options={{PERMISSIONS}} />
        </template>
      );
      const select = new DSelect();
      await select.open();
      const remove = select.optionElement("remove");

      assert.strictEqual(
        accessibleName(remove),
        i18n("access_control.manage.access_permission_remove"),
        "the name is the label alone"
      );
      assert.deepEqual(
        descriptions(remove),
        [i18n("access_control.manage.access_permission_remove_description")],
        "the description is read once"
      );
    });

    test("a caller's disabled permission stays disabled and keeps its description", async function (assert) {
      const options = [
        selectOption(PERMISSIONS[0], { disabled: true }),
        PERMISSIONS[1],
      ];

      await render(
        <template><DSelectPermission @options={{options}} /></template>
      );
      const select = new DSelect();
      await select.open();

      assert.dSelect(select).hasDisabledOption("view");
      assert.dSelect(select).hasOptionDescription("view", "Can view content");
      assert.false(select.option("edit").disabled);
    });

    test("Remove's wording comes from its texts", async function (assert) {
      const onRemove = () => {};

      await render(
        <template>
          <DSelectPermission
            @onRemove={{onRemove}}
            @options={{PERMISSIONS}}
            @texts={{hash
              removeLabel="Revoke access"
              removeDescription="Takes every permission away"
            }}
          />
        </template>
      );
      const select = new DSelect();
      await select.open();

      assert.dom(select.optionElement("remove")).includesText("Revoke access");
      assert
        .dSelect(select)
        .hasOptionDescription("remove", "Takes every permission away");
    });

    test("is named Permission unless the call site names it, and takes an id", async function (assert) {
      await render(
        <template>
          <DSelectPermission
            @id="row-permission"
            @options={{PERMISSIONS}}
            @value="view"
          />
          <DSelectPermission
            @options={{PERMISSIONS}}
            @texts={{hash ariaLabel="Permission for sam"}}
            @value="view"
          />
        </template>
      );
      const [named, custom] = findAll(".d-select").map(
        (root) => new DSelect(root)
      );

      assert.true(
        named.accessibleName().startsWith(i18n("select_permission.permission")),
        "the default name"
      );
      assert.true(
        custom.accessibleName().startsWith("Permission for sam"),
        "the call site's name"
      );
      assert.strictEqual(named.combobox().id, "row-permission");
    });

    test("can't be opened when disabled", async function (assert) {
      await render(
        <template>
          <DSelectPermission
            @disabled={{true}}
            @options={{PERMISSIONS}}
            @value="view"
          />
        </template>
      );
      const select = new DSelect();
      await select.open();

      assert.dSelect(select).isClosed();
    });
  }
);
