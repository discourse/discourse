import { tracked } from "@glimmer/tracking";
import { getOwner } from "@ember/owner";
import { click, find, findAll, render } from "@ember/test-helpers";
import { module, test } from "qunit";
import sinon from "sinon";
import Form from "discourse/components/form";
import { AUTO_GROUPS } from "discourse/lib/constants";
import loadAccessibleName from "discourse/lib/load-accessible-name";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import formKit from "discourse/tests/helpers/form-kit-helper";
import { logIn } from "discourse/tests/helpers/qunit-helpers";
import selectKit from "discourse/tests/helpers/select-kit-helper";
import dSelect from "discourse/tests/helpers/ui-kit/select/d-select-helper";
import DAccessControl from "discourse/ui-kit/d-access-control";
import DAccessControlField from "discourse/ui-kit/d-access-control-field";
import { i18n } from "discourse-i18n";

// A non-automatic group, plus the "logged_in_users" auto group (id: 5) which is one of
// the groups that defaults to view-only access when added.
const GROUPS = [
  {
    id: 42,
    name: "team_a",
    full_name: "Team A",
    automatic: false,
  },
  {
    id: AUTO_GROUPS.logged_in_users.id,
    name: "logged_in_users",
    full_name: "Logged In Users",
    automatic: true,
  },
  {
    id: AUTO_GROUPS.trust_level_0.id,
    name: "trust_level_0",
    full_name: "Trust level 0",
    automatic: true,
  },
];

const aclTarget = {
  type: "TestTarget",
  id: 123,
  name: "Test Target",
};

// Builds a controlled-component wrapper: `onChange` writes the next acl back into
// tracked state so the component re-renders the way it would in a real parent.
function controlledState(initialAcl = []) {
  return new (class {
    @tracked acl = initialAcl;
    onChangeCalls = [];

    onChange = (next) => {
      this.onChangeCalls.push(next);
      this.acl = next;
    };
  })();
}

/** Clicks a row's permission select, the first row's by default, and returns its driver. */
async function expandPermissionMenu(rowSelector = ".d-access-control__row") {
  const trigger = find(`${rowSelector} .d-access-control__permission`);
  await click(trigger);
  return dSelect(trigger);
}

async function selectPermission(permission, rowSelector) {
  await (await expandPermissionMenu(rowSelector)).select(permission);
}

function rowNames() {
  return findAll(".d-access-control__item-name").map((row) =>
    [...row.childNodes]
      .find((node) => node.textContent.trim())
      .textContent.trim()
  );
}

module("Integration | Component | DAccessControl", function (hooks) {
  setupRenderingTest(hooks);

  test("edits a local override and restores the inherited role", async function (assert) {
    this.site.access_control = { acl_inheritance: [aclTarget.type] };
    const state = controlledState();
    const row =
      '.d-access-control__row[data-row-type="group"][data-row-id="42"]';
    const caption = `${row} .d-access-control__inheritance-source`;
    const groupLink = `${row} [data-group-card="team_a"]`;
    this.site.groups = GROUPS;

    pretender.get("/access-control/inherited.json", () =>
      response({
        inherited_acl: [
          {
            type: "group",
            id: 42,
            display_name: "Team A",
            permission: "view",
            inherited_from: "Support",
            inherited_from_url: "/c/support/edit/security",
          },
        ],
      })
    );

    await render(
      <template>
        <DAccessControl
          @acl={{state.acl}}
          @aclTarget={{aclTarget}}
          @groups={{GROUPS}}
          @onChange={{state.onChange}}
        />
      </template>
    );

    assert.dom(row).hasClass("--inherited", "loads the parent's grant");
    assert.dom(caption).exists("shows where the role is inherited from");
    assert.dom(groupLink).hasText("Team A", "links the inherited group");
    assert.deepEqual(
      state.acl,
      [],
      "loading the inherited row leaves the local ACL empty"
    );

    await selectPermission("edit", row);

    assert.deepEqual(
      state.acl,
      [{ type: "group", id: 42, display_name: "Team A", permission: "edit" }],
      "changing the role creates a local grant without inheritance metadata"
    );
    assert
      .dom(caption)
      .doesNotExist("the local role is not described as inherited");
    assert.dom(groupLink).hasText("Team A", "links the overriding group");

    await selectPermission("remove", row);

    assert.deepEqual(
      state.acl,
      [],
      "restoring inheritance removes the local grant"
    );
    assert
      .dom(`${row} .d-access-control__permission`)
      .hasText(
        i18n("access_control.manage.access_permission_viewer"),
        "the inherited role is shown again"
      );
    assert
      .dom(caption)
      .hasText(
        i18n("access_control.manage.inherited_from", { source: "Support" }),
        "the inheritance source is shown again"
      );
    assert
      .dom(`${caption} a`)
      .hasAttribute(
        "href",
        "/c/support/edit/security",
        "the inheritance source is still linked"
      );
  });

  test("offers to restore inheritance only on rows that override an inherited role", async function (assert) {
    this.site.access_control = { acl_inheritance: [aclTarget.type] };
    const inheritedGrant = {
      type: "group",
      id: 42,
      display_name: "Team A",
      group_name: "team_a",
      permission: "view",
      inherited_from: "Support",
    };
    const groupMemberIds = ["7", "9"];

    pretender.get("/access-control/inherited.json", ({ queryParams }) =>
      response({
        inherited_acl:
          !queryParams.user_id || groupMemberIds.includes(queryParams.user_id)
            ? [inheritedGrant]
            : [],
      })
    );
    pretender.get("/access-control/grantees/search", () =>
      response({ users: [{ id: 9, username: "grace" }], groups: [] })
    );

    const state = controlledState([
      { type: "group", id: 42, display_name: "Team A", permission: "edit" },
      { type: "group", id: 43, display_name: "Team B", permission: "edit" },
      { type: "user", id: 7, username: "ada", permission: "edit" },
      { type: "user", id: 8, username: "bob", permission: "edit" },
    ]);

    await render(
      <template>
        <DAccessControl
          @acl={{state.acl}}
          @aclTarget={{aclTarget}}
          @groups={{GROUPS}}
          @onChange={{state.onChange}}
        />
      </template>
    );

    const chooser = selectKit(".d-access-control__chooser");
    await chooser.expand();
    await chooser.fillInFilter("grace");
    await chooser.selectRowByValue("user:9");

    const useInherited = i18n("access_control.manage.use_inherited_setting");
    const remove = i18n("access_control.manage.access_permission_remove");

    for (const [type, id, label, message] of [
      ["group", 42, useInherited, "a group overriding its inherited role"],
      ["group", 43, remove, "a group with only a local role"],
      ["user", 7, useInherited, "a saved user who inherits through a group"],
      ["user", 8, remove, "a saved user with only a local role"],
      ["user", 9, useInherited, "an added user who inherits through a group"],
    ]) {
      const row = `.d-access-control__row[data-row-type="${type}"][data-row-id="${id}"]`;
      const menu = await expandPermissionMenu(row);
      assert.dom(menu.optionElement("remove")).includesText(label, message);
      await expandPermissionMenu(row);
    }
  });

  test("hydrates missing group and user display names", async function (assert) {
    const state = controlledState([
      { type: "group", id: 42, permission: "edit" },
      {
        type: "user",
        id: 7,
        username: "alice",
        name: "alice",
        display_name: "",
        permission: "view",
      },
    ]);

    await render(
      <template>
        <DAccessControl
          @acl={{state.acl}}
          @groups={{GROUPS}}
          @onChange={{state.onChange}}
        />
      </template>
    );

    assert
      .dom(
        '.d-access-control__row[data-row-type="group"][data-row-id="42"] .d-access-control__item-name'
      )
      .hasText("Team A");
    assert
      .dom(
        '.d-access-control__row[data-row-type="user"][data-row-id="7"] .d-access-control__item-name'
      )
      .hasText("alice");
  });

  test("renders additional rows without fixed ACL entries", async function (assert) {
    const state = controlledState();

    await render(
      <template>
        <DAccessControl
          @acl={{state.acl}}
          @groups={{GROUPS}}
          @onChange={{state.onChange}}
        >
          <:additionalRows>
            <div class="d-access-control__row">Additional access</div>
          </:additionalRows>
        </DAccessControl>
      </template>
    );

    assert
      .dom(".d-access-control__rows")
      .hasText(
        "Additional access",
        "keeps additional access inside the ACL list"
      );
  });

  test("adds a group with the default permission via the preloaded grantee chooser", async function (assert) {
    const state = controlledState();

    await render(
      <template>
        <DAccessControl
          @acl={{state.acl}}
          @groups={{GROUPS}}
          @onChange={{state.onChange}}
        />
      </template>
    );

    assert
      .dom(".d-access-control__row")
      .doesNotExist("starts with no acl rows");

    const chooser = selectKit(".d-access-control__chooser");
    await chooser.expand();

    assert
      .dom(".d-access-control__chooser .select-kit-row[data-value='group:42']")
      .exists("availableGroups are listed in the chooser");

    await chooser.selectRowByValue("group:42");

    assert.strictEqual(
      state.onChangeCalls.length,
      1,
      "onChange is called when a group is chosen"
    );

    const [added] = state.onChangeCalls[0];
    assert.strictEqual(added.id, 42, "adds the chosen group");
    assert.strictEqual(added.type, "group", "marks the entry as a group");
    assert.strictEqual(
      added.display_name,
      "Team A",
      "sets the display name from the chosen group"
    );
    assert.strictEqual(
      added.permission,
      "edit",
      "applies the default edit permission for a regular group"
    );

    assert
      .dom(".d-access-control__row .d-access-control__item-name")
      .hasText("Team A", "renders the newly added group row");
  });

  test("announces each grantee it adds, with its permission", async function (assert) {
    const a11y = this.owner.lookup("service:a11y");
    const announced = () => a11y.announcementHistory.map(({ text }) => text);
    const state = controlledState();

    await render(
      <template>
        <DAccessControl
          @acl={{state.acl}}
          @groups={{GROUPS}}
          @onChange={{state.onChange}}
        />
      </template>
    );
    const chooser = selectKit(".d-access-control__chooser");
    await chooser.expand();
    await chooser.selectRowByValue("group:42");

    assert.true(
      announced().includes("Added Team A as Editor"),
      "a group is announced by the name its row shows"
    );

    await chooser.expand();
    await chooser.selectRowByValue(`group:${AUTO_GROUPS.trust_level_0.id}`);

    assert.true(
      announced().includes("Added Trust level 0 as Viewer"),
      "with the permission it was given"
    );
  });

  test("announces a grantee's new permission", async function (assert) {
    const a11y = this.owner.lookup("service:a11y");
    const state = controlledState([
      { type: "group", id: 1001, permission: "edit", display_name: "Alpha" },
      { type: "group", id: 1002, permission: "edit", display_name: "Beta" },
    ]);

    await render(
      <template>
        <DAccessControl
          @acl={{state.acl}}
          @groups={{GROUPS}}
          @onChange={{state.onChange}}
        />
      </template>
    );
    await selectPermission(
      "view",
      ".d-access-control__row[data-row-id='1002']"
    );

    assert.true(
      a11y.announcementHistory.some(
        ({ text }) => text === "Beta is now Viewer"
      ),
      "the change is announced by the row's name and the permission's label"
    );
  });

  test("announces a grantee made owner with the owner label", async function (assert) {
    const a11y = this.owner.lookup("service:a11y");
    const state = controlledState([
      {
        type: "user",
        id: 7,
        permission: "edit",
        username: "martin",
        display_name: "martin",
      },
    ]);

    await render(
      <template>
        <DAccessControl
          @acl={{state.acl}}
          @canManageOwners={{true}}
          @groups={{GROUPS}}
          @onChange={{state.onChange}}
        />
      </template>
    );
    await selectPermission(
      "owner",
      '.d-access-control__row[data-row-type="user"][data-row-id="7"]'
    );

    assert.true(
      a11y.announcementHistory.some(
        ({ text }) => text === "martin is now Owner"
      ),
      "the permission is named as the menu names it"
    );
  });

  test("announces the grantee it removes", async function (assert) {
    const a11y = this.owner.lookup("service:a11y");
    const state = controlledState([
      {
        type: "group",
        id: 999,
        permission: "view",
        display_name: "Some Group",
      },
      {
        type: "group",
        id: 1001,
        permission: "edit",
        display_name: "Another Group",
      },
    ]);

    await render(
      <template>
        <DAccessControl
          @acl={{state.acl}}
          @groups={{GROUPS}}
          @onChange={{state.onChange}}
        />
      </template>
    );
    await selectPermission("remove");

    assert.true(
      a11y.announcementHistory.some(
        ({ text }) => text === "Removed Another Group"
      ),
      "the removed row is announced by the name it showed"
    );
  });

  test("keeps focus on a row's permission button when its permission changes", async function (assert) {
    const a11y = this.owner.lookup("service:a11y");
    const state = controlledState([
      { type: "group", id: 1001, permission: "edit", display_name: "Alpha" },
      { type: "group", id: 1002, permission: "edit", display_name: "Beta" },
    ]);

    await render(
      <template>
        <DAccessControl
          @acl={{state.acl}}
          @groups={{GROUPS}}
          @onChange={{state.onChange}}
        />
      </template>
    );
    const beta = ".d-access-control__row[data-row-id='1002']";
    await selectPermission("view", beta);

    assert
      .dom(`${beta} .d-access-control__permission`)
      .isFocused("focus stays on the row's button")
      .hasText(i18n("access_control.manage.access_permission_viewer"));
    assert.true(
      a11y.announcementHistory.some(
        ({ text }) => text === "Beta is now Viewer"
      ),
      "the change is announced"
    );
  });

  test("moves focus to the next row after a removal, else the previous one", async function (assert) {
    const state = controlledState([
      { type: "group", id: 1001, permission: "edit", display_name: "Alpha" },
      { type: "group", id: 1002, permission: "edit", display_name: "Beta" },
      { type: "group", id: 1003, permission: "edit", display_name: "Gamma" },
    ]);
    const button = (id) =>
      `.d-access-control__row[data-row-id='${id}'] .d-access-control__permission`;

    await render(
      <template>
        <DAccessControl
          @acl={{state.acl}}
          @groups={{GROUPS}}
          @onChange={{state.onChange}}
        />
      </template>
    );
    await selectPermission(
      "remove",
      ".d-access-control__row[data-row-id='1002']"
    );

    assert.dom(button(1003)).isFocused("the next row takes focus");

    await selectPermission(
      "remove",
      ".d-access-control__row[data-row-id='1003']"
    );

    assert
      .dom(button(1001))
      .isFocused("the previous row takes focus at the end");
  });

  test("moves focus to the add box when the last grant is removed", async function (assert) {
    const state = controlledState([
      { type: "group", id: 1001, permission: "edit", display_name: "Alpha" },
    ]);

    await render(
      <template>
        <DAccessControl
          @acl={{state.acl}}
          @groups={{GROUPS}}
          @onChange={{state.onChange}}
        />
      </template>
    );
    await selectPermission("remove");

    assert.dom(".d-access-control__row").doesNotExist();
    assert
      .dom(".d-access-control__chooser .select-kit-header")
      .isFocused("the add box takes focus");
  });

  test("a read-only default group is added with the view permission", async function (assert) {
    const state = controlledState();

    await render(
      <template>
        <DAccessControl
          @acl={{state.acl}}
          @groups={{GROUPS}}
          @onChange={{state.onChange}}
        />
      </template>
    );

    const chooser = selectKit(".d-access-control__chooser");
    await chooser.expand();
    await chooser.selectRowByValue(`group:${AUTO_GROUPS.trust_level_0.id}`);

    const [added] = state.onChangeCalls[0];
    assert.strictEqual(
      added.permission,
      "view",
      "applies the default view permission for a read-only default group"
    );
  });

  test("searches grantees using the access control search endpoint", async function (assert) {
    pretender.get("/access-control/grantees/search", (request) => {
      assert.strictEqual(
        request.queryParams.term,
        "ada",
        "passes the filter term to the search endpoint"
      );

      return response({
        users: [
          {
            id: 7,
            username: "ada",
            name: "Ada Lovelace",
            avatar_template: "/letter_avatar_proxy/v4/letter/a/{size}.png",
          },
        ],
        groups: [],
      });
    });

    const state = controlledState();

    await render(
      <template>
        <DAccessControl
          @acl={{state.acl}}
          @aclTarget={{aclTarget}}
          @groups={{GROUPS}}
          @onChange={{state.onChange}}
        />
      </template>
    );

    const chooser = selectKit(".d-access-control__chooser");
    await chooser.expand();
    await chooser.fillInFilter("ada");
    await chooser.selectRowByValue("user:7");

    const [added] = state.onChangeCalls[0];
    assert.strictEqual(added.id, 7, "adds the chosen user");
    assert.strictEqual(added.type, "user", "marks the entry as a user");
    assert.strictEqual(
      added.display_name,
      "ada",
      "sets the display name from the site setting fallback"
    );
    assert.strictEqual(
      added.username,
      "ada",
      "keeps the username for avatar rendering"
    );
    assert
      .dom('.d-access-control__row [data-user-card="ada"]')
      .hasText("ada", "links the added user");
    assert.strictEqual(
      added.name,
      "Ada Lovelace",
      "keeps the name for avatar rendering"
    );
    assert.strictEqual(
      added.avatar_template,
      "/letter_avatar_proxy/v4/letter/a/{size}.png",
      "keeps the avatar template for avatar rendering"
    );
    assert.strictEqual(
      added.permission,
      "edit",
      "applies the default edit permission for a user"
    );
  });

  test("sorts newly selected users by name while respecting the display name setting", async function (assert) {
    const displayNameOnPosts = this.siteSettings.display_name_on_posts;
    const prioritizeUsernameInUx = this.siteSettings.prioritize_username_in_ux;
    this.siteSettings.display_name_on_posts = false;
    this.siteSettings.prioritize_username_in_ux = true;

    pretender.get("/access-control/grantees/search", () => {
      return response({
        users: [
          {
            id: 7,
            username: "edgar",
            name: "Edgar Allan Poe",
            avatar_template: "/letter_avatar_proxy/v4/letter/e/{size}.png",
          },
        ],
        groups: [],
      });
    });

    try {
      const state = controlledState([
        {
          type: "group",
          id: 999,
          permission: "edit",
          display_name: "Staff",
          mandatory: false,
        },
        {
          type: "user",
          id: 2,
          permission: "edit",
          display_name: "Aaron User",
          mandatory: false,
        },
        {
          type: "user",
          id: 3,
          permission: "edit",
          display_name: "Marco Bianchi",
          mandatory: false,
        },
        {
          type: "user",
          id: 4,
          permission: "edit",
          display_name: "Zoe User",
          mandatory: false,
        },
      ]);

      await render(
        <template>
          <DAccessControl
            @acl={{state.acl}}
            @aclTarget={{aclTarget}}
            @groups={{GROUPS}}
            @onChange={{state.onChange}}
          />
        </template>
      );

      const chooser = selectKit(".d-access-control__chooser");
      await chooser.expand();
      await chooser.fillInFilter("edgar");
      await chooser.selectRowByValue("user:7");

      const added = state.onChangeCalls[0].find(
        (entry) => entry.type === "user" && entry.id === 7
      );
      assert.strictEqual(
        added.display_name,
        "edgar",
        "uses the username as the display name when names are not prioritized"
      );
      assert.strictEqual(
        added.sort_name,
        "Edgar Allan Poe",
        "keeps the user's name as the sort key"
      );
      assert.deepEqual(
        rowNames(),
        ["Staff", "Aaron User", "edgar", "Marco Bianchi", "Zoe User"],
        "inserts the selected user according to the user's name"
      );
    } finally {
      this.siteSettings.display_name_on_posts = displayNameOnPosts;
      this.siteSettings.prioritize_username_in_ux = prioritizeUsernameInUx;
    }
  });

  test("transformPermissionOptions can change descriptions and add options", async function (assert) {
    const state = controlledState([
      {
        type: "group",
        id: 999,
        permission: "view",
        display_name: "Some Group",
      },
    ]);

    const transformPermissionOptions = (permissions) => [
      ...permissions.map((permission) =>
        permission.id === "view"
          ? { ...permission, description: "Custom view description" }
          : permission
      ),
      {
        id: "juggler",
        level: 3,
        name: "Juggler",
        description: "Full control",
      },
    ];

    await render(
      <template>
        <DAccessControl
          @acl={{state.acl}}
          @groups={{GROUPS}}
          @onChange={{state.onChange}}
          @transformPermissionOptions={{transformPermissionOptions}}
        />
      </template>
    );

    const menu = await expandPermissionMenu();

    assert
      .dSelect(menu)
      .hasOptionDescription(
        "view",
        "Custom view description",
        "uses the transformed description for an existing option"
      );

    assert
      .dSelect(menu)
      .hasOption("juggler", "renders the added permission option");
    assert
      .dom(menu.optionElement("juggler"))
      .includesText("Juggler", "the added option keeps its name");
  });

  test("loads multiple existing acl groups with their permissions", async function (assert) {
    const state = controlledState([
      {
        type: "group",
        id: 999,
        permission: "view",
        display_name: "Some Group",
      },
      {
        type: "group",
        id: 1001,
        permission: "edit",
        display_name: "Another Group",
      },
    ]);

    await render(
      <template>
        <DAccessControl
          @acl={{state.acl}}
          @groups={{GROUPS}}
          @onChange={{state.onChange}}
        />
      </template>
    );

    assert
      .dom(".d-access-control__row")
      .exists({ count: 2 }, "renders a row per acl entry");

    const rows = findAll(".d-access-control__row");

    assert
      .dom(".d-access-control__item-name", rows[0])
      .hasText("Another Group", "renders the first group name");
    assert
      .dom(".d-access-control__permission", rows[0])
      .hasText(
        i18n("access_control.manage.access_permission_editor"),
        "loads the first group's permission"
      );

    assert
      .dom(".d-access-control__item-name", rows[1])
      .hasText("Some Group", "renders the second group name");
    assert
      .dom(".d-access-control__permission", rows[1])
      .hasText(
        i18n("access_control.manage.access_permission_viewer"),
        "loads the second group's permission"
      );
  });

  test("the Remove option removes the acl row", async function (assert) {
    const state = controlledState([
      {
        type: "group",
        id: 999,
        permission: "view",
        display_name: "Some Group",
      },
      {
        type: "group",
        id: 1001,
        permission: "edit",
        display_name: "Another Group",
      },
    ]);

    await render(
      <template>
        <DAccessControl
          @acl={{state.acl}}
          @groups={{GROUPS}}
          @onChange={{state.onChange}}
        />
      </template>
    );

    assert.dom(".d-access-control__row").exists({ count: 2 });

    await selectPermission("remove");

    assert
      .dom(".d-access-control__row")
      .exists({ count: 1 }, "removes the row whose permission was removed");
    assert
      .dom(".d-access-control__item-name")
      .hasText("Some Group", "keeps the remaining row");
  });

  // VoiceOver read the visible name between two copies of the select's name
  // ("Permission for Some Group Some Group Permission for Some Group").
  test("speaks each grantee's name once, through its permission select", async function (assert) {
    const accessibleName = await loadAccessibleName();
    const state = controlledState([
      {
        type: "group",
        id: 999,
        permission: "view",
        display_name: "Some Group",
        mandatory: true,
      },
    ]);

    await render(
      <template>
        <DAccessControl
          @acl={{state.acl}}
          @groups={{GROUPS}}
          @onChange={{state.onChange}}
        />
      </template>
    );

    assert
      .dom(".d-access-control__item-name > [aria-hidden='true']")
      .hasText("Some Group", "the visible name is hidden from assistive tech");
    assert.true(
      accessibleName(find(".d-access-control__permission")).startsWith(
        i18n("access_control.manage.grantee_permission", {
          name: "Some Group",
        })
      ),
      "the permission select still names the grantee"
    );
    assert.strictEqual(
      find(".d-access-control__tooltip").closest("[aria-hidden]"),
      null,
      "the mandatory badge stays reachable"
    );
  });

  test("names each row's permission select after its grantee, with Remove last", async function (assert) {
    const accessibleName = await loadAccessibleName();
    const state = controlledState([
      {
        type: "group",
        id: 999,
        permission: "view",
        display_name: "Some Group",
      },
    ]);

    await render(
      <template>
        <DAccessControl
          @acl={{state.acl}}
          @groups={{GROUPS}}
          @onChange={{state.onChange}}
        />
      </template>
    );

    const permission = find(".d-access-control__permission");
    assert.dom(permission).hasAttribute("data-permission", "view");
    assert.true(
      accessibleName(permission).startsWith(
        i18n("access_control.manage.grantee_permission", {
          name: "Some Group",
        })
      ),
      "names the select after the row's grantee"
    );

    const menu = await expandPermissionMenu();

    assert
      .dSelect(menu)
      .hasOptions(["view", "edit", "remove"])
      .hasDividersBefore(
        ["remove"],
        "Remove follows the permissions, after a divider"
      );
  });

  test("calls the onChange arg when a permission changes", async function (assert) {
    const state = controlledState([
      {
        type: "group",
        id: 999,
        permission: "view",
        display_name: "Some Group",
      },
    ]);

    await render(
      <template>
        <DAccessControl
          @acl={{state.acl}}
          @groups={{GROUPS}}
          @onChange={{state.onChange}}
        />
      </template>
    );

    await selectPermission("edit");

    assert.strictEqual(
      state.onChangeCalls.length,
      1,
      "onChange is called once"
    );
    assert.strictEqual(
      state.onChangeCalls[0][0].permission,
      "edit",
      "onChange receives the acl with the updated permission"
    );
  });

  test("filters banned permissions for the matching grantee", async function (assert) {
    this.site.access_control = {
      banned_acl: {
        TestTarget: [
          { type: "group", id: 42, permission: "edit" },
          { type: "group", id: 42, permission: "manage" },
          { type: "group", id: 999, permission: "view" },
        ],
      },
    };
    const state = controlledState([
      {
        type: "group",
        id: 42,
        permission: "view",
        display_name: "Team A",
      },
    ]);

    const transformPermissionOptions = (permissions) => [
      ...permissions,
      {
        id: "manage",
        level: 3,
        name: "Manager",
        description: "Full control",
      },
    ];

    await render(
      <template>
        <DAccessControl
          @acl={{state.acl}}
          @aclTarget={{aclTarget}}
          @groups={{GROUPS}}
          @onChange={{state.onChange}}
          @transformPermissionOptions={{transformPermissionOptions}}
        />
      </template>
    );

    const menu = await expandPermissionMenu();

    assert
      .dSelect(menu)
      .hasOption("view", "keeps permissions not banned for this grantee")
      .hasNoOption("edit", "removes a banned default permission")
      .hasNoOption("manage", "removes a banned transformed permission")
      .hasOption("remove", "keeps the remove action");
  });

  test("allows an owner manager to remove their own owner row", async function (assert) {
    this.currentUser = logIn(this.owner);
    const currentUserId = this.currentUser.id;
    const coOwnerId = currentUserId + 1;
    const state = controlledState([
      {
        type: "user",
        id: currentUserId,
        permission: "owner",
        username: this.currentUser.username,
        display_name: this.currentUser.username,
      },
      {
        type: "user",
        id: coOwnerId,
        permission: "owner",
        username: "co-owner",
        display_name: "co-owner",
      },
    ]);
    const currentOwnerRow = `.d-access-control__row[data-row-type="user"][data-row-id="${currentUserId}"]`;

    await render(
      <template>
        <DAccessControl
          @acl={{state.acl}}
          @canManageOwners={{true}}
          @groups={{GROUPS}}
          @onChange={{state.onChange}}
        />
      </template>
    );

    await selectPermission("remove", currentOwnerRow);

    assert.deepEqual(
      state.onChangeCalls[0].map((entry) => entry.id),
      [coOwnerId],
      "removes the current user while retaining the co-owner"
    );
  });

  test("does not offer owner as a permission for ordinary rows", async function (assert) {
    const state = controlledState([
      {
        type: "group",
        id: 999,
        permission: "view",
        display_name: "Some Group",
      },
    ]);
    const transformPermissionOptions = (permissions) => [
      ...permissions,
      {
        id: "owner",
        level: 3,
        name: "Owner",
      },
    ];

    await render(
      <template>
        <DAccessControl
          @acl={{state.acl}}
          @groups={{GROUPS}}
          @onChange={{state.onChange}}
          @transformPermissionOptions={{transformPermissionOptions}}
        />
      </template>
    );

    const menu = await expandPermissionMenu();

    assert
      .dSelect(menu)
      .hasNoOption(
        "owner",
        "keeps the reserved owner permission out of the menu"
      );
  });

  test("sorts rows by mandatory and owner status, then type and name", async function (assert) {
    const state = controlledState([
      {
        type: "user",
        id: 1,
        permission: "edit",
        display_name: "Zoe User",
        mandatory: true,
      },
      {
        type: "group",
        id: 999,
        permission: "view",
        display_name: "Alpha Group",
        mandatory: true,
      },
      {
        type: "user",
        id: 2,
        permission: "edit",
        display_name: "Aaron User",
      },
      {
        type: "group",
        id: 1001,
        permission: "edit",
        display_name: "Beta Group",
      },
      {
        type: "group",
        id: 1002,
        permission: "view",
        display_name: "Apple Group",
      },
      {
        type: "user",
        id: 3,
        permission: "owner",
        display_name: "Owner User",
      },
    ]);

    await render(
      <template>
        <DAccessControl
          @acl={{state.acl}}
          @groups={{GROUPS}}
          @onChange={{state.onChange}}
        />
      </template>
    );

    assert.deepEqual(
      rowNames(),
      [
        "Alpha Group",
        "Zoe User",
        "Owner User",
        "Apple Group",
        "Beta Group",
        "Aaron User",
      ],
      "sorts mandatory rows by name, then owners, groups, and users"
    );
    assert.deepEqual(
      findAll(".d-access-control__row").map((row) => row.dataset.rowType),
      ["group", "user", "user", "group", "group", "user"],
      "keeps regular groups before regular users"
    );
    assert
      .dom(
        '.d-access-control__row[data-row-type="user"][data-row-id="3"] .d-access-control__permission'
      )
      .hasAttribute(
        "aria-disabled",
        "true",
        "locks the owner row without ownership management"
      );
  });

  test("injects mandatory acl rows for the target", async function (assert) {
    this.site.access_control = {
      mandatory_acl: {
        TestTarget: [{ type: "group", id: 42, permission: "edit" }],
      },
    };
    const state = controlledState();

    await render(
      <template>
        <DAccessControl
          @acl={{state.acl}}
          @aclTarget={{aclTarget}}
          @groups={{GROUPS}}
          @onChange={{state.onChange}}
        />
      </template>
    );

    assert
      .dom(".d-access-control__row")
      .exists({ count: 1 }, "renders the mandatory row");
    assert
      .dom(".d-access-control__row")
      .hasClass("--mandatory", "marks the row as mandatory");
    assert
      .dom(".d-access-control__item-name")
      .includesText("Team A", "renders the mandatory group's name");

    assert
      .dom(".d-access-control__permission")
      .hasText(
        i18n("access_control.manage.access_permission_editor"),
        "uses the mandatory permission"
      )
      .hasAttribute(
        "aria-disabled",
        "true",
        "locks the injected mandatory grant"
      );
    assert.strictEqual(
      state.onChangeCalls.length,
      0,
      "does not notify the parent during render"
    );
  });

  test("mandatory acl replaces an existing row for the same group", async function (assert) {
    this.site.access_control = {
      mandatory_acl: {
        TestTarget: [{ type: "group", id: 42, permission: "edit" }],
      },
    };
    const state = controlledState([
      {
        type: "group",
        id: 42,
        permission: "view",
        display_name: "Team A",
      },
    ]);

    await render(
      <template>
        <DAccessControl
          @acl={{state.acl}}
          @aclTarget={{aclTarget}}
          @groups={{GROUPS}}
          @onChange={{state.onChange}}
        />
      </template>
    );

    assert
      .dom(".d-access-control__row")
      .exists({ count: 1 }, "does not render a duplicate group row");

    assert
      .dom(".d-access-control__permission")
      .hasText(
        i18n("access_control.manage.access_permission_editor"),
        "uses the mandatory permission"
      );
  });
});

module(
  "Integration | Component | DAccessControl | new select controls",
  function (hooks) {
    setupRenderingTest(hooks);

    hooks.beforeEach(function () {
      this.siteSettings.enable_new_select_controls = true;
    });

    test("lists the groups that can still be added on open", async function (assert) {
      const state = controlledState([
        { type: "group", id: 42, permission: "edit" },
      ]);

      await render(
        <template>
          <DAccessControl
            @acl={{state.acl}}
            @groups={{GROUPS}}
            @onChange={{state.onChange}}
          />
        </template>
      );
      await dSelect(".d-access-control__chooser").open();

      assert
        .dSelect(".d-access-control__chooser")
        .hasOptions(
          ["logged_in_users", "trust_level_0"],
          "a granted group is left out, automatic groups first"
        );
    });

    test("adds a group with the default permission", async function (assert) {
      const state = controlledState();

      await render(
        <template>
          <DAccessControl
            @acl={{state.acl}}
            @groups={{GROUPS}}
            @onChange={{state.onChange}}
          />
        </template>
      );
      const chooser = dSelect(".d-access-control__chooser");
      await chooser.select("team_a");

      assert.strictEqual(state.onChangeCalls.length, 1);
      const [added] = state.onChangeCalls[0];
      assert.deepEqual(
        [added.id, added.type, added.name, added.display_name],
        [42, "group", "team_a", "Team A"]
      );
      assert.strictEqual(added.permission, "edit");
      assert.false(added.metadata.auto_group);
      assert
        .dom(".d-access-control__row .d-access-control__item-name")
        .hasText("Team A", "the new row is drawn");

      await chooser.open();
      assert
        .dSelect(chooser)
        .hasNoOption("team_a", "the added group is no longer offered");
    });

    test("moves focus to the add box when the last grant is removed", async function (assert) {
      const state = controlledState([
        { type: "group", id: 1001, permission: "edit", display_name: "Alpha" },
      ]);

      await render(
        <template>
          <DAccessControl
            @acl={{state.acl}}
            @groups={{GROUPS}}
            @onChange={{state.onChange}}
          />
        </template>
      );
      await selectPermission("remove");

      assert.dom(".d-access-control__row").doesNotExist();
      assert
        .dom(dSelect(".d-access-control__chooser").combobox())
        .isFocused("the add box takes focus");
    });

    test("announces each grantee it adds, with its permission", async function (assert) {
      const a11y = this.owner.lookup("service:a11y");
      const announced = () => a11y.announcementHistory.map(({ text }) => text);
      const state = controlledState();

      await render(
        <template>
          <DAccessControl
            @acl={{state.acl}}
            @groups={{GROUPS}}
            @onChange={{state.onChange}}
          />
        </template>
      );
      const chooser = dSelect(".d-access-control__chooser");
      await chooser.select("team_a");

      assert.true(
        announced().includes("Added Team A as Editor"),
        "a group is announced by the name its row shows"
      );

      await chooser.select("trust_level_0");

      assert.true(
        announced().includes("Added Trust level 0 as Viewer"),
        "with the permission it was given"
      );

      const added = state.onChangeCalls[1].at(-1);
      assert.strictEqual(
        added.permission,
        "view",
        "a read-only default group is added as a viewer"
      );
      assert.true(added.metadata.auto_group, "and keeps its group metadata");
    });

    test("searches the access control endpoint for the target and adds a user", async function (assert) {
      const params = [];
      pretender.get("/access-control/grantees/search", (request) => {
        params.push(request.queryParams);
        return response({
          users: [
            {
              id: 7,
              username: "ada",
              name: "Ada Lovelace",
              avatar_template: "/letter_avatar_proxy/v4/letter/a/{size}.png",
            },
          ],
          groups: [],
        });
      });
      const state = controlledState();

      await render(
        <template>
          <DAccessControl
            @acl={{state.acl}}
            @aclTarget={{aclTarget}}
            @groups={{GROUPS}}
            @onChange={{state.onChange}}
          />
        </template>
      );
      const chooser = dSelect(".d-access-control__chooser");
      await chooser.search("ada");
      await chooser.select("ada");

      assert.deepEqual(
        params,
        [{ term: "ada", acl_target: "TestTarget" }],
        "the typed term is searched once, for the target"
      );
      const [added] = state.onChangeCalls[0];
      assert.deepEqual(
        [added.id, added.type, added.username, added.name],
        [7, "user", "ada", "Ada Lovelace"]
      );
      assert.strictEqual(
        added.avatar_template,
        "/letter_avatar_proxy/v4/letter/a/{size}.png"
      );
      assert.strictEqual(added.display_name, "ada");
      assert.strictEqual(added.permission, "edit");
    });

    test("a group no permission can be granted to is listed as disallowed", async function (assert) {
      this.site.access_control = {
        banned_acl: {
          TestTarget: [
            { type: "group", id: 42, permission: "view" },
            { type: "group", id: 42, permission: "edit" },
          ],
        },
      };
      const state = controlledState();

      await render(
        <template>
          <DAccessControl
            @acl={{state.acl}}
            @aclTarget={{aclTarget}}
            @groups={{GROUPS}}
            @onChange={{state.onChange}}
          />
        </template>
      );
      const chooser = dSelect(".d-access-control__chooser");
      await chooser.open();

      assert.dSelect(chooser).hasDisabledOption("team_a");
      assert
        .dom(".d-group-option__reason", chooser.optionElement("team_a"))
        .hasText(i18n("access_control.manage.disallowed"));

      await chooser.select("team_a");
      assert.strictEqual(state.onChangeCalls.length, 0, "it can't be added");
    });
  }
);

module("Integration | Component | DAccessControlField", function (hooks) {
  setupRenderingTest(hooks);

  test("submits propagation on the selected grant", async function (assert) {
    this.site.access_control = { acl_propagation: [aclTarget.type] };
    const qa = {
      type: "group",
      id: 42,
      permission: "view",
      display_name: "QA",
    };
    const productLead = {
      type: "user",
      id: 7,
      permission: "view",
      display_name: "Product lead",
    };
    const initial = { acl: [qa, productLead] };
    const expectedAcl = [qa, { ...productLead, apply_to_children: true }];
    let submitted;
    const onSubmit = (value) => (submitted = value);

    pretender.post("/access-control/evaluate.json", (request) => {
      assert.deepEqual(
        JSON.parse(request.requestBody),
        {
          target_type: aclTarget.type,
          target_id: aclTarget.id,
          new_acl: expectedAcl,
        },
        "the proposed scope is sent on only the changed grant"
      );
      return response({});
    });

    await render(
      <template>
        <Form @data={{initial}} @onSubmit={{onSubmit}} as |form|>
          <DAccessControlField
            @aclTarget={{aclTarget}}
            @form={{form}}
            @isNew={{true}}
            @title="Permissions"
          />
          <form.Submit />
        </Form>
      </template>
    );

    assert
      .dom(".d-access-control__propagation-heading")
      .hasText(
        i18n("access_control.manage.propagate_column"),
        "labels the checkbox column"
      );

    await click('[data-row-id="7"] .d-access-control__grant-propagation');
    assert
      .dom('[data-row-id="42"] .d-access-control__grant-propagation')
      .isNotChecked("leaves the other grantee's checkbox off");
    await click("button[type=submit]");

    assert.deepEqual(
      submitted.acl,
      expectedAcl,
      "the final form payload carries the grant scope"
    );
  });

  test("binds a named field and updates FormKit without an onChange callback", async function (assert) {
    this.currentUser = logIn(this.owner);
    this.site.groups = GROUPS;
    this.data = {
      permissions: [
        {
          type: "user",
          id: this.currentUser.id,
          permission: "owner",
          username: this.currentUser.username,
          display_name: this.currentUser.username,
        },
      ],
    };
    this.onSubmit = sinon.spy();
    pretender.post("/access-control/evaluate.json", (request) => {
      const payload = JSON.parse(request.requestBody);
      assert.strictEqual(
        payload.target_type,
        aclTarget.type,
        "evaluates the target class"
      );
      assert.strictEqual(
        payload.new_acl.find((entry) => entry.type === "group").id,
        42,
        "evaluates the named field value"
      );
      return response({});
    });

    await render(
      <template>
        <Form @data={{this.data}} @onSubmit={{this.onSubmit}} as |form|>
          <DAccessControlField
            @aclTarget={{aclTarget}}
            @form={{form}}
            @name="permissions"
            @title="Permissions"
          />
          <form.Submit />
        </Form>
      </template>
    );

    const chooser = selectKit(".d-access-control__chooser");
    await chooser.expand();
    await chooser.selectRowByValue("group:42");
    await formKit().submit();

    const data = this.onSubmit.firstCall.args[0];
    assert.strictEqual(
      data.permissions.find((entry) => entry.type === "group").permission,
      "edit",
      "submits the updated permissions"
    );
    assert.false(
      Object.hasOwn(data, "acl"),
      "does not create the default acl field"
    );
  });

  test("reports confirmed access loss and allows submission", async function (assert) {
    this.currentUser = logIn(this.owner);
    const dialog = getOwner(this).lookup("service:dialog");
    sinon.stub(dialog, "confirm").resolves(true);

    pretender.post("/access-control/evaluate.json", () =>
      response(422, {
        errors: ["You will lose permission to manage this target."],
        extras: {
          current_user_will_lose_permission: true,
          loss_warning_permissions: ["manage"],
        },
      })
    );

    this.data = {
      acl: [
        {
          type: "user",
          id: this.currentUser.id,
          permission: "owner",
          username: this.currentUser.username,
          display_name: this.currentUser.username,
        },
      ],
    };
    this.onChange = sinon.spy();
    this.onSubmit = sinon.spy();
    this.onAccessLossConfirmed = sinon.spy();

    await render(
      <template>
        <Form @data={{this.data}} @onSubmit={{this.onSubmit}} as |form|>
          <DAccessControlField
            @aclTarget={{aclTarget}}
            @form={{form}}
            @onAccessLossConfirmed={{this.onAccessLossConfirmed}}
            @onChange={{this.onChange}}
            @title="Access"
          />
          <form.Submit />
        </Form>
      </template>
    );

    await formKit().submit();

    assert.true(this.onSubmit.calledOnce, "the form submits");
    assert.deepEqual(
      this.onAccessLossConfirmed.firstCall.args,
      [{ permissions: ["manage"] }],
      "the confirmed warning permissions are reported"
    );
  });

  test("prevents an existing target from submitting without an owner", async function (assert) {
    this.data = {
      acl: [
        {
          type: "user",
          id: 7,
          permission: "owner",
          username: "martin",
          display_name: "martin",
        },
      ],
    };
    this.onSubmit = sinon.spy();
    pretender.post("/access-control/evaluate.json", () => response({}));

    await render(
      <template>
        <Form @data={{this.data}} @onSubmit={{this.onSubmit}} as |form|>
          <DAccessControlField
            @aclTarget={{aclTarget}}
            @canManageOwners={{true}}
            @form={{form}}
            @title="Access"
          />
          <form.Submit />
        </Form>
      </template>
    );

    await selectPermission(
      "remove",
      '.d-access-control__row[data-row-type="user"][data-row-id="7"]'
    );
    await formKit().submit();

    assert
      .form()
      .field("acl")
      .hasError(
        i18n("access_control.manage.owner_required", {
          typeName: aclTarget.name,
        }),
        "explains that the final owner cannot be removed"
      );
    assert.false(this.onSubmit.called, "does not submit the ownerless ACL");
  });
});
