import { click, visit } from "@ember/test-helpers";
import { test } from "qunit";
import { cloneJSON } from "discourse/lib/object";
import pretender, {
  fixturesByUrl,
  response,
} from "discourse/tests/helpers/create-pretender";
import formKit from "discourse/tests/helpers/form-kit-helper";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";

const ACCESS_CONTROL = {
  acl_inheritance: ["Category"],
  acl_propagation: ["Category"],
  mandatory_acl: {},
  banned_acl: {},
};

const ADMINS = {
  type: "group",
  id: 1,
  permission: "manage_private_spaces",
  name: "admins",
  display_name: "Admins",
};

const STAFF = {
  type: "group",
  id: 3,
  permission: "moderate",
  name: "staff",
  display_name: "Staff",
  apply_to_children: true,
};

const SAVE_BUTTON = ".d-floating-control-bar .btn-primary";

function propagation(id) {
  return `.d-access-control__row[data-row-type="group"][data-row-id="${id}"] .d-access-control__grant-propagation`;
}

function rowSelector(id) {
  return `.d-access-control__row[data-row-type="group"][data-row-id="${id}"]`;
}

function latestSavePayload() {
  const request = pretender.handledRequests.findLast(
    ({ method, requestBody }) => method === "PUT" && requestBody
  );
  return JSON.parse(request.requestBody);
}

function categoryPayload(acl) {
  const payload = cloneJSON(fixturesByUrl["/c/1/show.json"]);
  if (acl) {
    payload.category.acl = cloneJSON(acl);
  }
  return payload;
}

function stubAcl(server, acl) {
  server.get("/c/bug/find_by_slug.json", () => response(categoryPayload(acl)));
  server.get("/categories/find", () =>
    response({ categories: [categoryPayload(acl).category] })
  );
  server.get("/access-control/inherited.json", () =>
    response({ inherited_acl: [] })
  );
  server.post("/access-control/evaluate.json", () => response({}));
}

function editorFetches() {
  return pretender.handledRequests.filter(({ url }) =>
    /^\/(c\/(bug\/find_by_slug|1\/show)\.json|categories\/find)/.test(url)
  );
}

acceptance("Category Edit - Moderation ACL", function (needs) {
  needs.user({ admin: true });
  needs.site({ access_control: ACCESS_CONTROL });
  needs.pretender((server) => stubAcl(server, [ADMINS, STAFF]));

  test("saves a mixed-scope edit that survives a tab switch", async function (assert) {
    await visit("/c/bug/edit/security");

    assert.dom(propagation(1)).isNotChecked();
    assert.dom(propagation(3)).isChecked();

    await click(propagation(1));
    await click(propagation(3));

    await visit("/c/bug/edit/general");
    await visit("/c/bug/edit/security");

    assert.dom(propagation(1)).isChecked("keeps the edit after a tab switch");
    assert.dom(propagation(3)).isNotChecked("keeps the cleared flag");

    await click(SAVE_BUTTON);

    assert.deepEqual(
      latestSavePayload().acl,
      [
        {
          type: "group",
          id: 1,
          permission: "manage_private_spaces",
          apply_to_children: true,
        },
        {
          type: "group",
          id: 3,
          permission: "moderate",
          apply_to_children: false,
        },
      ],
      "sends the complete list with each grant's own scope"
    );

    assert.dom(propagation(1)).isChecked("form is reloaded from the save");
    assert.dom(propagation(3)).isNotChecked();
  });

  test("saving twice uses the saved ACL as the baseline", async function (assert) {
    await visit("/c/bug/edit/security");
    await click(propagation(1));
    await click(SAVE_BUTTON);

    assert.true(latestSavePayload().acl[0].apply_to_children);

    await visit("/c/bug/edit/general");
    await formKit().field("name").fillIn("renamed");
    await click(SAVE_BUTTON);

    const payload = latestSavePayload();
    assert.strictEqual(payload.name, "renamed", "the second save happened");
    assert.false("acl" in payload, "does not resend the saved ACL");

    await visit("/c/bug/edit/security");
    await click(propagation(1));
    await click(SAVE_BUTTON);

    assert.false(
      latestSavePayload().acl[0].apply_to_children,
      "reverting to the original is a change from the saved baseline"
    );
  });

  test("an unchanged ACL is not sent with an ordinary save", async function (assert) {
    await visit("/c/bug/edit/security");
    await visit("/c/bug/edit/general");
    await formKit().field("name").fillIn("renamed");
    await click(SAVE_BUTTON);

    const payload = latestSavePayload();
    assert.strictEqual(payload.name, "renamed", "the ordinary save happened");
    assert.false("acl" in payload, "leaves the ACL alone");
  });

  test("clearing every grant sends an explicit empty list", async function (assert) {
    await visit("/c/bug/edit/security");

    for (const id of [1, 3]) {
      await click(`${rowSelector(id)} .d-access-control__permission`);
      await click(
        `${rowSelector(id)} .d-access-control__permission-option[data-permission-id="remove"]`
      );
    }

    assert.dom(".d-access-control__row").doesNotExist();

    await click(SAVE_BUTTON);

    assert.deepEqual(latestSavePayload().acl, []);
  });

  test("offers only category permissions and no owner controls", async function (assert) {
    await visit("/c/bug/edit/security");

    await click(`${rowSelector(3)} .d-access-control__permission`);

    const options = [
      ...document.querySelectorAll(".d-access-control__permission-option"),
    ].map((option) => option.dataset.permissionId);

    assert.deepEqual(options, ["moderate", "manage_private_spaces", "remove"]);
    assert.dom('[data-permission-id="owner"]').doesNotExist();
    assert.dom(".d-access-control__row--owner").doesNotExist();
  });
});

acceptance("Category Edit - Moderation ACL, inherited", function (needs) {
  needs.user({ admin: true });
  needs.site({ access_control: ACCESS_CONTROL });
  needs.pretender((server) => {
    stubAcl(server, [ADMINS]);
    server.get("/access-control/inherited.json", () =>
      response({
        inherited_acl: [
          {
            type: "group",
            id: 3,
            permission: "moderate",
            name: "staff",
            display_name: "Staff",
            inherited_from: "Parent",
            inherited_from_url: "/c/ancestor/parent/edit/security",
          },
        ],
      })
    );
  });

  test("shows inherited grants without adding them to the saved ACL", async function (assert) {
    await visit("/c/bug/edit/security");

    const request = pretender.handledRequests.find(({ url }) =>
      url.startsWith("/access-control/inherited.json")
    );
    assert.true(
      request.url.includes("target_type=Category&target_id=1"),
      "requests the category's inherited grants"
    );
    assert.dom(rowSelector(3)).hasClass("--inherited");
    const caption = `${rowSelector(3)} .d-access-control__inheritance-source`;
    assert
      .dom(caption)
      .hasText("Role inherited from Parent", "identifies the source category");
    assert
      .dom(`${caption} a`)
      .hasText("Parent", "links the source category name")
      .hasAttribute(
        "href",
        "/c/ancestor/parent/edit/security",
        "links to the source category's Security tab"
      );

    await click(propagation(1));
    await click(SAVE_BUTTON);

    assert.deepEqual(
      latestSavePayload().acl.map(({ id }) => id),
      [1],
      "only local grants are sent"
    );
  });
});

acceptance("Category Edit - Moderation ACL, empty", function (needs) {
  needs.user({ admin: true });
  needs.site({
    access_control: {
      ...ACCESS_CONTROL,
      mandatory_acl: {
        Category: [
          { type: "group", id: 1, permission: "manage_private_spaces" },
        ],
      },
    },
  });
  needs.pretender((server) => stubAcl(server, []));

  test("shows the mandatory admins grant when no grants are saved", async function (assert) {
    await visit("/c/bug/edit/security");

    assert
      .dom(rowSelector(1))
      .hasClass("--mandatory", "the admins grant is mandatory");
    assert
      .dom(`${rowSelector(1)} .d-access-control__permission`)
      .hasText("Space manager", "admins have the Space manager role")
      .isDisabled("the role is locked");
    assert
      .dom(propagation(1))
      .isDisabled("the admins grant cannot propagate")
      .hasProperty("indeterminate", true, "shows the mixed checkbox state");
  });
});

acceptance("Category Edit - Moderation ACL, feature off", function (needs) {
  needs.user({ admin: true });
  needs.site({ access_control: ACCESS_CONTROL });
  needs.pretender((server) => stubAcl(server, null));

  test("is hidden when the server does not serialize an ACL", async function (assert) {
    await visit("/c/bug/edit/security");

    assert.dom(".category-permissions-table").exists();
    assert.dom(".d-access-control").doesNotExist();
  });
});

acceptance("Category Edit - Moderation ACL, non-admin", function (needs) {
  needs.user({ admin: false, moderator: true });
  needs.site({ access_control: ACCESS_CONTROL });
  needs.pretender((server) => stubAcl(server, [ADMINS]));

  test("is hidden and never requests the admin payload", async function (assert) {
    await visit("/c/bug/edit/security");

    assert.dom(".category-permissions-table").exists();
    assert.dom(".d-access-control").doesNotExist();
    assert.false(
      pretender.handledRequests.some(
        ({ url }) =>
          url.startsWith("/c/1/show.json") || url.includes("include_acl")
      )
    );
  });
});

acceptance("Category Edit - Moderation ACL, fetches", function (needs) {
  needs.user({ admin: true });
  needs.site({ access_control: ACCESS_CONTROL });
  needs.pretender((server) => stubAcl(server, [ADMINS]));

  test("reads the ACL with the editor's single category request", async function (assert) {
    await visit("/c/bug/edit/security");

    const fetches = editorFetches();
    assert.strictEqual(fetches.length, 1, "no separate ACL fetch");
    assert.true(fetches[0].url.includes("include_acl=true"));
    assert.dom(rowSelector(1)).exists();
  });
});

acceptance("Category Edit - Moderation ACL, lazy loaded", function (needs) {
  needs.user({ admin: true });
  needs.site({ access_control: ACCESS_CONTROL, lazy_load_categories: true });
  needs.pretender((server) => stubAcl(server, [ADMINS]));

  test("reads the ACL with the editor's single category request", async function (assert) {
    await visit("/c/bug/edit/security");

    const fetches = editorFetches();
    assert.strictEqual(fetches.length, 1, "no separate ACL fetch");
    assert.true(fetches[0].url.includes("include_acl=true"));
    assert.dom(rowSelector(1)).exists();
  });
});
