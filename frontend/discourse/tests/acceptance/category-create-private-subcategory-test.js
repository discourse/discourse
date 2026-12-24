import { click, currentURL, fillIn, visit } from "@ember/test-helpers";
import { test } from "qunit";
import { cloneJSON } from "discourse/lib/object";
import Category from "discourse/models/category";
import pretender, {
  fixturesByUrl,
  response,
} from "discourse/tests/helpers/create-pretender";
import formKit from "discourse/tests/helpers/form-kit-helper";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";
import selectKit from "discourse/tests/helpers/select-kit-helper";
import { i18n } from "discourse-i18n";

const DROPDOWN = ".tag-category-admin-dropdown";
const MODAL = ".create-private-subcategory-modal";

function allowCreation(canCreate = true) {
  Category.findBySlugPath(["bug"]).setProperties({
    can_manage_private_space: true,
    can_create_private_subcategory: canCreate,
  });
}

async function openModal() {
  const dropdown = selectKit(DROPDOWN);
  await dropdown.expand();
  await dropdown.selectRowByValue("createPrivateSubcategory");
}

function stubShow(accessGroups, readRestricted = accessGroups.length > 0) {
  pretender.get("/c/1/show.json", () =>
    response({
      category: {
        id: 1,
        name: "bug",
        can_manage_private_space: true,
        read_restricted: readRestricted,
        restricted_child_access_groups: accessGroups,
      },
    })
  );
}

function stubCreated(id, name, slug) {
  pretender.post("/categories/1/create_restricted_child.json", () =>
    response(201, {
      category: {
        id,
        name,
        slug,
        parent_category_id: 1,
        read_restricted: true,
      },
    })
  );
  pretender.get(`/c/bug/${slug}/${id}/l/latest.json`, () =>
    response(cloneJSON(fixturesByUrl["/c/bug/1/l/latest.json"]))
  );
}

function createRequests() {
  return pretender.handledRequests.filter(
    (request) =>
      request.method === "POST" &&
      request.url === "/categories/1/create_restricted_child.json"
  );
}

acceptance("Create private subcategory", function (needs) {
  needs.user();

  test("keeps the plain edit button without the server capability", async function (assert) {
    allowCreation(false);

    await visit("/c/bug");

    assert.dom(DROPDOWN).doesNotExist();
    assert.dom(".navigation-controls .edit-category").exists();
  });

  test("edits the category from the dropdown", async function (assert) {
    allowCreation();
    stubShow([]);

    await visit("/c/bug");
    const dropdown = selectKit(DROPDOWN);
    await dropdown.expand();
    await dropdown.selectRowByValue("editCategory");

    assert.strictEqual(currentURL(), "/c/bug/edit/general");
  });

  test("creates a private child under a public parent without a group choice", async function (assert) {
    allowCreation();
    stubShow([]);
    stubCreated(777, "Private space", "private-space");

    await visit("/c/bug");
    assert
      .dom(".navigation-controls .edit-category")
      .doesNotExist("the dropdown replaces the edit button");

    const dropdown = selectKit(DROPDOWN);
    await dropdown.expand();
    assert
      .dom(".name", dropdown.rowByValue("createPrivateSubcategory").el())
      .hasText(i18n("category.create_private_subcategory.button"));
    assert.false(
      dropdown.rowByValue("editTag").exists(),
      "offers no tag option without a tag"
    );

    await dropdown.selectRowByValue("createPrivateSubcategory");
    assert.dom(MODAL).exists();
    assert.dom(`${MODAL} select`).doesNotExist();

    await formKit().field("name").fillIn("Private space");
    await formKit().field("description").fillIn("A quiet place");
    await click(`${MODAL} .form-kit__button.btn-primary`);

    const [request] = createRequests();
    assert.strictEqual(
      request.requestBody,
      "name=Private+space&description=A+quiet+place"
    );
    assert.strictEqual(currentURL(), "/c/bug/private-space/777");
  });

  test("submits the single selected eligible group for a restricted parent", async function (assert) {
    allowCreation();
    stubShow([{ id: 42, name: "visible-group" }]);
    stubCreated(778, "Grouped", "grouped");

    await visit("/c/bug");
    await openModal();

    await formKit().field("name").fillIn("Grouped");
    await formKit().field("accessGroupId").select("42");
    await click(`${MODAL} .form-kit__button.btn-primary`);

    const [request] = createRequests();
    assert.true(request.requestBody.includes("access_group_id=42"));
  });

  test("requires a group selection for a restricted parent", async function (assert) {
    allowCreation();
    stubShow([{ id: 42, name: "visible-group" }]);
    stubCreated(779, "Needs group", "needs-group");

    await visit("/c/bug");
    await openModal();

    assert.dom(`${MODAL} select`).exists();

    await formKit().field("name").fillIn("Needs group");
    await click(`${MODAL} .form-kit__button.btn-primary`);

    assert.strictEqual(createRequests().length, 0);
    assert.dom(MODAL).exists();
  });

  test("reports no eligible groups for a restricted parent and blocks submit", async function (assert) {
    allowCreation();
    stubShow([], true);

    await visit("/c/bug");
    await openModal();

    assert
      .dom(`${MODAL}__no-groups`)
      .includesText(
        i18n("category.create_private_subcategory.no_eligible_groups")
      );
    assert.dom(`${MODAL} select`).doesNotExist();
    assert.dom(`${MODAL} .form-kit__button.btn-primary`).isDisabled();
    assert.strictEqual(createRequests().length, 0);
  });

  test("blocks submit and shows the error when the parent reload fails", async function (assert) {
    allowCreation();
    pretender.get("/c/1/show.json", () =>
      response(500, { errors: ["Parent reload failed"] })
    );

    await visit("/c/bug");
    await openModal();

    assert.dom(`${MODAL}__error`).includesText("Parent reload failed");
    assert.dom(`${MODAL}__no-groups`).doesNotExist();
    assert.dom(`${MODAL} .form-kit__button.btn-primary`).isDisabled();
    assert.strictEqual(createRequests().length, 0);
  });

  test("shows the server error and keeps the form open", async function (assert) {
    allowCreation();
    stubShow([]);
    pretender.post("/categories/1/create_restricted_child.json", () =>
      response(422, { errors: ["Name has already been taken"] })
    );

    await visit("/c/bug");
    await openModal();
    await formKit().field("name").fillIn("Taken");
    await click(`${MODAL} .form-kit__button.btn-primary`);

    assert.dom(MODAL).exists();
    assert.dom(`${MODAL}__error`).includesText("Name has already been taken");
    assert.strictEqual(currentURL(), "/c/bug");
  });

  test("requires a name", async function (assert) {
    allowCreation();
    stubShow([]);

    await visit("/c/bug");
    await openModal();
    await fillIn(`${MODAL} .form-kit__control-input`, "");
    await click(`${MODAL} .form-kit__button.btn-primary`);

    assert.strictEqual(createRequests().length, 0);
  });
});
