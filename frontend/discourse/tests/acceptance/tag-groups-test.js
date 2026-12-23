import { click, fillIn, visit } from "@ember/test-helpers";
import { test } from "qunit";
import { setPrefix } from "discourse/lib/get-url";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";
import selectKit from "discourse/tests/helpers/select-kit-helper";
import dSelect from "discourse/tests/helpers/ui-kit/select/d-select-helper";
import { i18n } from "discourse-i18n";

acceptance("Tag Groups", function (needs) {
  let savedTagGroup;

  needs.user();
  needs.settings({ tagging_enabled: true });
  needs.hooks.beforeEach(() => (savedTagGroup = null));
  needs.pretender((server, helper) => {
    const tagGroups = {
      tag_group: {
        id: 42,
        name: "test tag group",
        tags: [{ id: 1, name: "monkey", slug: "monkey" }],
        parent_tag: [],
        one_per_topic: false,
        permissions: { 0: 1 },
      },
    };

    server.post("/tag_groups", () => helper.response(tagGroups));
    server.get("/tag_groups/42", () => helper.response(tagGroups));
    server.put("/tag_groups/42", (request) => {
      savedTagGroup = JSON.parse(request.requestBody).tag_group;
      return helper.response(tagGroups);
    });
    server.get("/forum/tag_groups", () =>
      helper.response({ tag_groups: [tagGroups.tag_group] })
    );
    server.get("/groups/search.json", () => {
      return helper.response([
        {
          id: 88,
          name: "tl1",
        },
        {
          id: 89,
          name: "tl2",
        },
      ]);
    });
  });

  // parity: tag-groups.save-delete
  test("tag groups can be saved and deleted", async function (assert) {
    const tags = selectKit(".group-tags-list .tag-chooser");

    await visit("/tag_groups");
    await click(".tag-group-content .btn.btn-primary");

    await fillIn(".tag-group-content .group-name input", "test tag group");

    await tags.expand();
    await tags.selectRowByName("monkey");
    await click(".tag-group-content .btn.btn-primary");
    await click(".tag-groups-sidebar li:first-child a");

    await tags.expand();
    await tags.deselectItemByName("monkey");
    assert.dom(".tag-group-content .btn.btn-danger").isEnabled();
  });

  // parity: tag-groups.permissions.groups
  test("tag groups can have multiple groups added to them", async function (assert) {
    const tags = selectKit(".tag-chooser");
    const groups = selectKit(".group-chooser");

    await visit("/tag_groups");
    await click(".tag-group-content .btn.btn-primary");

    await fillIn(".tag-group-content .group-name input", "test tag group");
    await tags.expand();
    await tags.selectRowByName("monkey");

    await click("#visible-permission");
    await groups.expand();
    await groups.selectRowByIndex(1);
    await groups.selectRowByIndex(0);

    assert.dom(".tag-group-content .btn.btn-primary").isEnabled();

    await click(".tag-group-content .btn.btn-primary");
    await click(".tag-groups-sidebar li:first-child a");

    assert
      .dom(".tag-groups-sidebar")
      .exists("tag group is saved and displayed in the sidebar");
  });

  test("saves tags and a single parent tag with the new controls", async function (assert) {
    this.siteSettings.enable_new_select_controls = true;
    await visit("/tag_groups/42");

    assert
      .dom(".group-tags-list .d-select, .parent-tag-section .d-select")
      .exists({ count: 2 }, "both tag controls render DSelect");
    assert
      .dom(".tag-group-content .select-kit.tag-chooser")
      .doesNotExist("replaces both legacy tag choosers");

    const tags = dSelect(".group-tags-list .d-select");
    await tags.selectByName("gazelle");
    await tags.close();
    const parent = dSelect(".parent-tag-section .d-select");
    await parent.selectByName("dog");
    assert.dSelect(parent).hasName("dog", "holds one parent tag");
    await parent.close();
    await click(".tag-group-content .btn.btn-primary");

    assert.deepEqual(
      savedTagGroup.tags,
      [
        { id: 1, name: "monkey" },
        { id: 2, name: "gazelle" },
      ],
      "preserves held tags and serializes the added tag"
    );
    assert.deepEqual(
      savedTagGroup.parent_tag,
      [{ id: 3, name: "dog" }],
      "saves the parent in the legacy shape"
    );
  });

  // parity: tag-groups.parent-tag
  test("saves the chosen parent tag", async function (assert) {
    await visit("/tag_groups/42");

    const parentTag = selectKit(".parent-tag-section .tag-chooser");
    await parentTag.expand();
    await parentTag.selectRowByName("dog");

    await click(".tag-group-content .btn.btn-primary");

    assert.deepEqual(
      savedTagGroup.parent_tag,
      [{ id: 3, name: "dog" }],
      "saves the chosen tag as the parent tag"
    );
  });

  // parity: tag-groups.empty-state
  test("without tag groups, invites creating the first one", async function (assert) {
    await visit("/tag_groups");

    assert.dom(".tag-groups-sidebar").doesNotExist();
    assert
      .dom(".tag-group-content h3")
      .hasText(i18n("tagging.groups.about_heading_empty"));
    assert
      .dom(".tag-group-content .btn-primary")
      .hasText(i18n("tagging.groups.new"));
  });

  // parity: tag-groups.back-to-tags.subfolder
  test("going back to tags supports subfolder", async function (assert) {
    setPrefix("/forum");

    await visit("/tag_groups");
    assert
      .dom("a.tag-groups--back")
      .hasAttribute("href", "/forum/tags", "supports subfolder");
  });

  test("tag group permissions save the picked groups with the new controls", async function (assert) {
    this.siteSettings.enable_new_select_controls = true;
    await visit("/tag_groups/42");
    await click("#visible-permission");

    assert
      .dom(".tag-group-content .select-kit.group-chooser")
      .doesNotExist("replaces the legacy group choosers");
    const groups = dSelect(
      "#visible-permission-label + .group-access-control .d-select"
    );
    await groups.open();
    assert.dSelect(groups).hasNoOption(0, "everyone isn't offered");
    await groups.selectByName("Staff");
    await groups.selectByName("Trust Level 1");
    await groups.close();
    await click(".tag-group-content .btn.btn-primary");

    assert.deepEqual(
      savedTagGroup.permissions,
      { 0: 3, 3: 1, 11: 1 },
      "the picked groups can use the tags, everyone else only sees them"
    );
  });
});

acceptance("Tag Groups - tagging disabled", function (needs) {
  needs.user();
  needs.settings({ tagging_enabled: false });

  // parity: tag-groups.tagging-disabled
  test("says tagging is off", async function (assert) {
    await visit("/tag_groups");

    assert
      .dom(".tag-group-content .alert")
      .hasText(i18n("tagging.groups.disabled"));
  });
});
