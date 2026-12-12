import { click, render } from "@ember/test-helpers";
import { module, test } from "qunit";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import DAccessControlRow from "discourse/ui-kit/d-access-control/-internals/row";
import { i18n } from "discourse-i18n";

const ROW = ".d-access-control__row";
const PERMISSION_BUTTON = ".d-access-control__permission";
const INHERITANCE_SOURCE = ".d-access-control__inheritance-source";
const MANDATORY_BADGE = ".d-access-control__tooltip";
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
  permission: "view",
  inherited_from: "Support",
  group_name: "support_team",
  display_name: "Support Team",
};

function permissionOption(permission) {
  return `.d-access-control__permission-option[data-permission-id="${permission}"]`;
}

function optionLabel(permission) {
  return `${permissionOption(permission)} .d-access-control__permission-label`;
}

async function renderRow(
  rowOverrides = {},
  {
    canManageOwners = false,
    hasInheritedAssignments = false,
    isNew = false,
    onPermissionChange = () => {},
    onPropagationChange,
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
  const permissionName = (id) =>
    permissionOptions.find((option) => option.id === id)?.name ?? id;

  await render(
    <template>
      <DAccessControlRow
        @canManageOwners={{canManageOwners}}
        @hasInheritedAssignments={{hasInheritedAssignments}}
        @isNew={{isNew}}
        @onPermissionChange={{onPermissionChange}}
        @onPropagationChange={{onPropagationChange}}
        @permissionName={{permissionName}}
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

    await click(PERMISSION_BUTTON);

    assert
      .dom(optionLabel("view"))
      .hasText(
        i18n("access_control.manage.access_permission_viewer"),
        "labels Viewer"
      );
    assert
      .dom(optionLabel("edit"))
      .hasText(
        i18n("access_control.manage.access_permission_editor"),
        "labels Editor"
      );
    assert
      .dom(optionLabel("remove"))
      .hasText(
        i18n("access_control.manage.access_permission_remove"),
        "offers to remove the local grant"
      );

    await click(permissionOption("edit"));

    assert.verifySteps(["edit"], "reports the selected permission ID");
  });

  test("shows the source of a group's inherited role", async function (assert) {
    await renderRow(
      { inherited: true, inheritedEntry: INHERITED_GRANT },
      { hasInheritedAssignments: true, onPropagationChange: () => {} }
    );

    assert.dom(ROW).hasClass("--inherited", "marks the row as inherited");
    assert
      .dom(".d-access-control__grant-propagation")
      .doesNotExist("the scope is configured on the inherited grant's source");
    assert.dom(INHERITANCE_SOURCE).hasText(
      i18n("access_control.manage.inherited_from", {
        permission: i18n("access_control.manage.access_permission_viewer"),
        source: "Support",
      }),
      "shows the inherited role and the parent that grants it"
    );

    await click(PERMISSION_BUTTON);

    assert.dom(permissionOption("edit")).exists("can set a local role");
    assert
      .dom(permissionOption("remove"))
      .doesNotExist("has no local grant to remove");
  });

  test("shows a user's local role alongside the role inherited through a group", async function (assert) {
    await renderRow(
      { ...USER_ROW, inheritedEntry: INHERITED_GRANT },
      {
        hasInheritedAssignments: true,
        onPermissionChange: (role) => assert.step(role),
      }
    );

    assert
      .dom(PERMISSION_BUTTON)
      .hasText(
        i18n("access_control.manage.access_permission_editor"),
        "shows the local Editor role on the button"
      );
    assert.dom(INHERITANCE_SOURCE).hasText(
      i18n("access_control.manage.inherited_via_group", {
        permission: i18n("access_control.manage.access_permission_viewer"),
        source: "Support",
        group: "support_team",
      }),
      "shows the inherited Viewer role with the parent and group handle"
    );

    await click(PERMISSION_BUTTON);

    assert
      .dom(optionLabel("remove"))
      .hasText(
        i18n("access_control.manage.use_inherited_setting"),
        "offers to restore the inherited role"
      );

    await click(permissionOption("remove"));

    assert.verifySteps(
      ["remove"],
      "reports that the local grant should be removed"
    );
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
    assert.dom(PERMISSION_BUTTON).isDisabled("locks the permission menu");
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
      .isDisabled("locks the owner menu");
  });

  test("offers only Owner and Remove when managing an existing owner", async function (assert) {
    await renderRow(
      { ...USER_ROW, permission: "owner", owner: true },
      { canManageOwners: true, hasInheritedAssignments: true }
    );

    await click(PERMISSION_BUTTON);

    assert
      .dom(permissionOption("owner"))
      .exists("keeps the current Owner role");
    assert
      .dom(
        `${permissionOption("owner")} .d-access-control__permission-description`
      )
      .hasText(
        i18n("access_control.manage.access_permission_owner_description", {
          target: TARGET_NAME,
        }),
        "describes the owner's control over the target"
      );
    assert
      .dom(optionLabel("remove"))
      .hasText(
        i18n("access_control.manage.access_permission_remove"),
        "offers Remove even when the target has inherited grants"
      );
    assert
      .dom(".d-access-control__permission-option")
      .exists({ count: 2 }, "offers only Owner and Remove");
  });

  test("offers ownership for a user when ownership can be managed", async function (assert) {
    await renderRow(USER_ROW, { canManageOwners: true });

    await click(PERMISSION_BUTTON);

    assert.dom(permissionOption("owner")).exists("offers Owner for the user");
  });

  test("does not offer ownership for a group", async function (assert) {
    await renderRow(GROUP_ROW, { canManageOwners: true });

    await click(PERMISSION_BUTTON);

    assert
      .dom(permissionOption("owner"))
      .doesNotExist("keeps Owner out of group menus");
  });

  test("does not offer ownership for a user on a new target", async function (assert) {
    await renderRow(USER_ROW, { canManageOwners: true, isNew: true });

    await click(PERMISSION_BUTTON);

    assert
      .dom(permissionOption("owner"))
      .doesNotExist("keeps Owner out during target creation");
  });

  test("does not offer ownership for a user without ownership management", async function (assert) {
    await renderRow(USER_ROW);

    await click(PERMISSION_BUTTON);

    assert
      .dom(permissionOption("owner"))
      .doesNotExist("keeps Owner out for this editor");
  });
});
