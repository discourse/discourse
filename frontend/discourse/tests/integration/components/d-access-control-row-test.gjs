import { click, render } from "@ember/test-helpers";
import { module, test } from "qunit";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import dSelect from "discourse/tests/helpers/ui-kit/select/d-select-helper";
import DAccessControlRow from "discourse/ui-kit/d-access-control/-internals/row";
import { i18n } from "discourse-i18n";

const ROW = ".d-access-control__row";
const ITEM_NAME = ".d-access-control__item-name";
const PERMISSION_BUTTON = ".d-access-control__permission";
const INHERITANCE_SOURCE = ".d-access-control__inheritance-source";
const MANDATORY_BADGE = ".d-access-control__tooltip";
const REMOVE_BUTTON = ".d-access-control__remove";
const TARGET_NAME = "Test Target";

const GROUP_ROW = {
  id: 42,
  type: "group",
  display_name: "Support Team",
  permission: "view",
  inherited: false,
  mandatory: false,
  owner: false,
};

const USER_ROW = {
  id: 7,
  type: "user",
  display_name: "martin",
  username: "martin",
  avatar_template: "/letter_avatar_proxy/v4/letter/m/{size}.png",
  permission: "edit",
};

const INHERITED_GRANT = {
  type: "group",
  inherited_from: "Support",
  group_name: "support_team",
  display_name: "Support Team",
};

async function renderRow(
  rowOverrides = {},
  {
    canManageOwners = false,
    isNew = false,
    onPermissionChange = () => {},
    onPropagationChange,
    onRemove = () => {},
  } = {}
) {
  const row = { ...GROUP_ROW, ...rowOverrides };
  const permissionOptions = [
    {
      id: "view",
      name: i18n("access_control.manage.access_permission_viewer"),
    },
    {
      id: "edit",
      name: i18n("access_control.manage.access_permission_editor"),
    },
  ];
  await render(
    <template>
      <DAccessControlRow
        @canManageOwners={{canManageOwners}}
        @isNew={{isNew}}
        @onPermissionChange={{onPermissionChange}}
        @onPropagationChange={{onPropagationChange}}
        @onRemove={{onRemove}}
        @permissionOptions={{permissionOptions}}
        @row={{row}}
        @targetName={{TARGET_NAME}}
      />
    </template>
  );
}

module("Integration | Component | DAccessControlRow", function (hooks) {
  setupRenderingTest(hooks);

  test("shows a group's role and reports the role selected from the menu", async function (assert) {
    await renderRow({}, { onPermissionChange: (role) => assert.step(role) });

    assert
      .dom(".d-access-control__item-name")
      .hasText("Support Team", "shows the group's name");
    assert.dom(".d-icon-user-group").exists("shows the group icon");

    const menu = dSelect(PERMISSION_BUTTON);
    await menu.open();

    assert
      .dom(menu.optionElement("view"))
      .includesText(
        i18n("access_control.manage.access_permission_viewer"),
        "labels Viewer"
      );
    assert
      .dom(menu.optionElement("edit"))
      .includesText(
        i18n("access_control.manage.access_permission_editor"),
        "labels Editor"
      );
    assert
      .dom(menu.optionElement("remove"))
      .includesText(
        i18n("access_control.manage.access_permission_remove"),
        "offers to remove the local grant"
      );
    assert
      .dom(REMOVE_BUTTON)
      .doesNotExist("has no separate button without the children column");

    await menu.select("edit");

    assert.verifySteps(["edit"], "reports the selected permission ID");
  });

  test("links a user's name to their profile and card", async function (assert) {
    await renderRow({ ...USER_ROW, display_name: "Martin B" });

    assert
      .dom(`${ITEM_NAME} a`)
      .hasText("Martin B", "links the displayed name")
      .hasAttribute("href", "/u/martin", "links to the user's profile")
      .hasAttribute("data-user-card", "martin", "opens the user card");
  });

  test("links a group's name and keeps the inherited category link", async function (assert) {
    this.site.groups = [{ id: 42, name: "support_team" }];

    await renderRow(
      {
        inherited: true,
        inheritedEntry: {
          ...INHERITED_GRANT,
          inherited_from_url: "/c/support/edit/security",
        },
      },
      { onPropagationChange: () => {} }
    );

    assert
      .dom(`${ITEM_NAME} > a`)
      .hasText("Support Team", "links the displayed name")
      .hasAttribute("href", "/g/support_team", "links to the group's page")
      .hasAttribute("data-group-card", "support_team", "opens the group card");
    assert
      .dom(`${INHERITANCE_SOURCE} a`)
      .hasText("Support", "keeps the source category link")
      .hasAttribute(
        "href",
        "/c/support/edit/security",
        "still points to the source category"
      );
    assert
      .dom(PERMISSION_BUTTON)
      .doesNotHaveAttribute("aria-disabled", "keeps the permission menu");
    assert
      .dom(".d-access-control__grant-propagation")
      .exists("keeps the propagation checkbox");
  });

  test("shows a plain name for a group the viewer cannot see", async function (assert) {
    this.site.groups = [];

    await renderRow();

    assert.dom(ITEM_NAME).hasText("Support Team", "shows the group's name");
    assert.dom(`${ITEM_NAME} a`).doesNotExist("does not link the name");
  });

  test("shows the source of a group's inherited role", async function (assert) {
    await renderRow(
      { inherited: true, inheritedEntry: INHERITED_GRANT },
      { onPropagationChange: () => {} }
    );

    assert.dom(ROW).hasClass("--inherited", "marks the row as inherited");
    assert
      .dom(".d-access-control__grant-propagation")
      .isDisabled("propagation is configured on the inherited grant's source")
      .hasProperty("indeterminate", true, "shows the mixed checkbox state");
    assert.dom(INHERITANCE_SOURCE).hasText(
      i18n("access_control.manage.inherited_from", {
        source: "Support",
      }),
      "identifies the parent that granted the role"
    );

    const menu = dSelect(PERMISSION_BUTTON);
    await menu.open();

    assert.dSelect(menu).hasOption("edit", "can set a local role");
    assert.dSelect(menu).hasNoOption("remove", "has no local grant to remove");
  });

  test("shows a user's local role without an inheritance source and offers to restore the inherited role", async function (assert) {
    await renderRow(
      { ...USER_ROW, inheritedEntry: INHERITED_GRANT },
      {
        onRemove: () => assert.step("remove"),
      }
    );

    assert
      .dom(PERMISSION_BUTTON)
      .hasText(
        i18n("access_control.manage.access_permission_editor"),
        "shows the local Editor role on the button"
      );
    assert
      .dom(INHERITANCE_SOURCE)
      .doesNotExist("does not describe the local role as inherited");

    const menu = dSelect(PERMISSION_BUTTON);
    await menu.open();

    assert
      .dom(menu.optionElement("remove"))
      .includesText(
        i18n("access_control.manage.use_inherited_setting"),
        "offers to restore the inherited role"
      );

    await menu.select("remove");

    assert.verifySteps(
      ["remove"],
      "reports that the local grant should be removed"
    );
  });

  test("removes a local grant with a button beside the propagation checkbox", async function (assert) {
    await renderRow(
      {},
      { onPropagationChange: () => {}, onRemove: () => assert.step("remove") }
    );

    const menu = dSelect(PERMISSION_BUTTON);
    await menu.open();
    assert
      .dSelect(menu)
      .hasOptions(["view", "edit"], "the menu only offers roles");
    await menu.close();

    assert
      .dom(REMOVE_BUTTON)
      .hasAttribute(
        "title",
        i18n("access_control.manage.remove_grantee", { name: "Support Team" }),
        "names the grantee it removes"
      );
    await click(REMOVE_BUTTON);

    assert.verifySteps(["remove"], "reports the removal");
  });

  test("restores an inherited role with a button beside the propagation checkbox", async function (assert) {
    await renderRow(
      { inheritedEntry: INHERITED_GRANT },
      { onPropagationChange: () => {}, onRemove: () => assert.step("remove") }
    );

    const menu = dSelect(PERMISSION_BUTTON);
    await menu.open();
    assert
      .dSelect(menu)
      .hasOptions(["view", "edit"], "the menu only offers roles");
    await menu.close();

    assert.dom(REMOVE_BUTTON).hasAttribute(
      "title",
      i18n("access_control.manage.use_inherited_setting_for", {
        name: "Support Team",
      }),
      "says that the inherited role comes back"
    );
    assert
      .dom(`${REMOVE_BUTTON} .d-icon-arrow-rotate-left`)
      .exists("does not look like a deletion");
    await click(REMOVE_BUTTON);

    assert.verifySteps(["remove"], "reports that the local grant should go");
  });

  test("has no remove button for grants that cannot be removed", async function (assert) {
    await renderRow(
      { mandatory: true, permission_menu_disabled: true },
      { onPropagationChange: () => {} }
    );
    assert.dom(REMOVE_BUTTON).doesNotExist("a mandatory grant has no button");

    await renderRow(
      { inherited: true, inheritedEntry: INHERITED_GRANT },
      { onPropagationChange: () => {} }
    );
    assert.dom(REMOVE_BUTTON).doesNotExist("an inherited grant has no button");
  });

  test("reports a change to the local grant's propagation checkbox", async function (assert) {
    await renderRow(
      { applyToChildren: true },
      {
        onPropagationChange: (value) =>
          assert.step(value ? "propagate" : "local"),
      }
    );

    const checkbox = ".d-access-control__grant-propagation";
    assert.dom(checkbox).isChecked("reflects the current scope of the grant");

    await click(checkbox);

    assert.verifySteps(
      ["local"],
      "reports that the grant should apply locally"
    );
  });

  test("shows and locks a mandatory grant", async function (assert) {
    await renderRow({
      mandatory: true,
      permission_menu_disabled: true,
      inheritedEntry: INHERITED_GRANT,
    });

    assert.dom(ROW).hasClass("--mandatory", "marks the row as mandatory");
    assert
      .dom(MANDATORY_BADGE)
      .hasText(
        i18n("access_control.manage.mandatory"),
        "shows the mandatory badge"
      );
    assert.dSelect(PERMISSION_BUTTON).isDisabled("locks the permission menu");
    assert
      .dom(INHERITANCE_SOURCE)
      .doesNotExist("hides the inherited role for a mandatory grant");
  });

  test("renders a read-only owner with their avatar and no mandatory badge", async function (assert) {
    await renderRow({
      ...USER_ROW,
      permission: "owner",
      owner: true,
      permission_menu_disabled: true,
      inheritedEntry: INHERITED_GRANT,
    });

    assert.dom(ROW).hasClass("--owner", "marks the row as the owner");
    assert
      .dom(ROW)
      .doesNotHaveClass("--mandatory", "keeps owner styling separate");
    assert
      .dom(".d-access-control__item-name")
      .hasText("martin", "shows the owner's name");
    assert.dom(".avatar").exists("shows the owner's avatar");
    assert.dom(MANDATORY_BADGE).doesNotExist("omits the mandatory badge");
    assert
      .dom(INHERITANCE_SOURCE)
      .doesNotExist("omits inherited access for the owner");
    assert
      .dom(PERMISSION_BUTTON)
      .hasText(
        i18n("access_control.manage.access_permission_owner"),
        "labels the role Owner"
      )
      .hasAttribute("aria-disabled", "true", "locks the owner menu");
  });

  test("offers only Owner and Remove when managing an existing owner", async function (assert) {
    await renderRow(
      {
        ...USER_ROW,
        permission: "owner",
        owner: true,
        inheritedEntry: INHERITED_GRANT,
      },
      { canManageOwners: true }
    );

    const menu = dSelect(PERMISSION_BUTTON);
    await menu.open();

    assert.dSelect(menu).hasOption("owner", "keeps the current Owner role");
    assert.dSelect(menu).hasOptionDescription(
      "owner",
      i18n("access_control.manage.access_permission_owner_description", {
        target: TARGET_NAME,
      }),
      "describes the owner's control over the target"
    );
    assert
      .dom(menu.optionElement("remove"))
      .includesText(
        i18n("access_control.manage.access_permission_remove"),
        "offers Remove even when the owner has an inherited grant"
      );
    assert
      .dSelect(menu)
      .hasOptions(["owner", "remove"], "offers only Owner and Remove");
  });

  test("offers ownership for a user when ownership can be managed", async function (assert) {
    await renderRow(USER_ROW, { canManageOwners: true });

    const menu = dSelect(PERMISSION_BUTTON);
    await menu.open();

    assert.dSelect(menu).hasOption("owner", "offers Owner for the user");
  });

  test("does not offer ownership for a group", async function (assert) {
    await renderRow(GROUP_ROW, { canManageOwners: true });

    const menu = dSelect(PERMISSION_BUTTON);
    await menu.open();

    assert.dSelect(menu).hasNoOption("owner", "keeps Owner out of group menus");
  });

  test("does not offer ownership for a user on a new target", async function (assert) {
    await renderRow(USER_ROW, { canManageOwners: true, isNew: true });

    const menu = dSelect(PERMISSION_BUTTON);
    await menu.open();

    assert
      .dSelect(menu)
      .hasNoOption("owner", "keeps Owner out during target creation");
  });

  test("does not offer ownership for a user without ownership management", async function (assert) {
    await renderRow(USER_ROW);

    const menu = dSelect(PERMISSION_BUTTON);
    await menu.open();

    assert
      .dSelect(menu)
      .hasNoOption("owner", "keeps Owner out for this editor");
  });
});
