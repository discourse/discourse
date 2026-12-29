import { click, currentURL, fillIn, visit } from "@ember/test-helpers";
import { test } from "qunit";
import sinon from "sinon";
import { cloneJSON } from "discourse/lib/object";
import DiscourseURL from "discourse/lib/url";
import pretender, {
  fixturesByUrl,
} from "discourse/tests/helpers/create-pretender";
import formKit from "discourse/tests/helpers/form-kit-helper";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";
import selectKit from "discourse/tests/helpers/select-kit-helper";
import dSelect from "discourse/tests/helpers/ui-kit/select/d-select-helper";
import { NO_VALUE_OPTION } from "discourse/ui-kit/d-native-select";
import { i18n } from "discourse-i18n";

function latestCategorySavePayload() {
  const request = pretender.handledRequests.findLast(
    ({ method, requestBody }) => method === "PUT" && requestBody
  );

  return JSON.parse(request.requestBody);
}

acceptance("Category Edit", function (needs) {
  needs.user();
  needs.settings({ email_in: true, tagging_enabled: true });

  test("Editing the category", async function (assert) {
    await visit("/c/bug");

    await click("button.edit-category");
    assert.strictEqual(
      currentURL(),
      "/c/bug/edit/general",
      "jumps to the correct screen"
    );

    assert.dom(".category-breadcrumb .badge-category").hasText("bug");
    assert.dom(".category-name-style__square").exists("shows the saved style");
    await fillIn("input.category-name", "testing");
    assert.dom("input.category-name").hasValue("testing");

    await visit("/c/bug/edit/topic-template");
    await fillIn(".d-editor-input", "this is the new topic template");

    await click(".d-floating-control-bar .btn-primary");
    assert.strictEqual(
      currentURL(),
      "/c/bug/edit/topic-template",
      "stays on the topic template screen"
    );

    await visit("/c/bug/edit/settings");
    await formKit().field("search_priority").select(1);

    await click(".d-floating-control-bar .btn-primary");
    assert.strictEqual(
      currentURL(),
      "/c/bug/edit/settings",
      "stays on the settings screen"
    );

    sinon.stub(DiscourseURL, "routeTo");

    await click(".edit-category-security a");
    assert.true(
      DiscourseURL.routeTo.calledWith("/c/bug/edit/security"),
      "tab routing works"
    );
  });

  test("Editing required tag groups", async function (assert) {
    await visit("/c/bug/edit/tags");

    assert.dom("#category-minimum-tags").exists();

    assert.dom(".form-kit__collection").doesNotExist();

    await click(".add-required-tag-group");
    assert.dom(".form-kit__collection .form-kit__row").exists({ count: 1 });

    await click(".add-required-tag-group");
    assert.dom(".form-kit__collection .form-kit__row").exists({ count: 2 });

    await click(".delete-required-tag-group");
    assert.dom(".form-kit__collection .form-kit__row").exists({ count: 1 });

    const tagGroupChooser = selectKit(
      ".form-kit__collection .form-kit__row .tag-group-chooser"
    );
    await tagGroupChooser.expand();
    await tagGroupChooser.selectRowByValue("TagGroup1");

    await click(".d-floating-control-bar .btn-primary");
    assert.dom(".form-kit__collection .form-kit__row").exists({ count: 1 });

    await click(".delete-required-tag-group");
    assert.dom(".form-kit__collection").doesNotExist();

    assert
      .dom(".d-floating-control-bar")
      .exists("save banner stays visible when collection is emptied");
  });

  test("the allowed tag groups field prompts for an optional list", async function (assert) {
    this.siteSettings.enable_new_select_controls = true;
    await visit("/c/bug/edit/tags");

    assert
      .dom(dSelect("#category-allowed-tag-groups").combobox())
      .hasAttribute("placeholder", i18n("category.tag_groups_placeholder"));
  });

  test("Editing allowed tags and tag groups", async function (assert) {
    await visit("/c/bug/edit/tags");

    await formKit().field("allowed_tags").selectByName("monkey");
    await formKit().control("#category-allowed-tag-groups").select("TagGroup1");

    await click(".d-floating-control-bar .btn-primary");

    const payload = latestCategorySavePayload();
    assert.deepEqual(payload.allowed_tags, ["monkey"]);
    assert.deepEqual(payload.allowed_tag_groups, ["TagGroup1"]);

    await formKit().field("allowed_tags").deselectByName("monkey");
    await formKit()
      .control("#category-allowed-tag-groups")
      .deselectByValue("TagGroup1");

    await click(".d-floating-control-bar .btn-primary");

    const removePayload = latestCategorySavePayload();
    assert.deepEqual(removePayload.allowed_tags, []);
    assert.deepEqual(removePayload.allowed_tag_groups, []);
  });

  test("Editing parent category (disabled Uncategorized)", async function (assert) {
    this.siteSettings.allow_uncategorized_topics = false;

    await visit("/c/bug/edit");
    const categoryChooser = selectKit(".category-chooser");
    await categoryChooser.expand();
    await categoryChooser.selectRowByValue(6);

    await categoryChooser.expand();

    const names = [...categoryChooser.rows()].map((row) => row.dataset.name);
    assert.true(Boolean(categoryChooser.clearButton()));
    assert.false(names.includes("Uncategorized"));
  });

  test("Editing parent category (enabled Uncategorized)", async function (assert) {
    this.siteSettings.allow_uncategorized_topics = true;

    await visit("/c/bug/edit");
    const categoryChooser = selectKit(".category-chooser");
    await categoryChooser.expand();
    await categoryChooser.selectRowByValue(6);

    await categoryChooser.expand();

    const names = [...categoryChooser.rows()].map((row) => row.dataset.name);
    assert.true(Boolean(categoryChooser.clearButton()));
    assert.false(names.includes("Uncategorized"));
  });

  test("Index Route", async function (assert) {
    await visit("/c/bug/edit");
    assert.strictEqual(
      currentURL(),
      "/c/bug/edit/general",
      "redirects to the general tab"
    );
  });

  test("Slugless Route", async function (assert) {
    await visit("/c/1-category/edit");
    assert.strictEqual(
      currentURL(),
      "/c/1-category/edit/general",
      "goes to the general tab"
    );
    assert.dom("input.category-name").hasValue("bug");
  });

  test("Error Saving", async function (assert) {
    await visit("/c/bug/edit/settings");

    // eslint-disable-next-line ember/require-valid-css-selector-in-test-helpers -- FormKit fillIn(value), not Ember fillIn(selector)
    await formKit().field("email_in").fillIn("duplicate@example.com");
    await click(".d-floating-control-bar .btn-primary");

    assert.dom(".dialog-body").hasText(
      i18n("generic_error_with_reason", {
        error: "duplicate email",
      })
    );

    await click(".dialog-footer .btn-primary");
    assert.dom(".dialog-body").doesNotExist();
  });

  test("Nested subcategory error when saving", async function (assert) {
    this.siteSettings.max_category_nesting = 3;

    await visit("/c/bug/edit");

    const categoryChooser = selectKit(".category-chooser.single-select");
    await categoryChooser.expand();
    await categoryChooser.selectRowByValue(1002);

    await click(".d-floating-control-bar .btn-primary");

    assert.dom(".dialog-body").hasText(
      i18n("generic_error_with_reason", {
        error: "subcategory nested under another subcategory",
      })
    );

    await click(".dialog-footer .btn-primary");
    assert.dom(".dialog-body").doesNotExist();

    assert
      .dom(".category-breadcrumb .category-drop-header[data-value='1002']")
      .doesNotExist("doesn't show the nested subcategory in the breadcrumb");

    assert
      .dom(".category-breadcrumb .single-select-header[data-value='1002']")
      .doesNotExist("clears the category chooser");
  });

  test("Subcategory list settings", async function (assert) {
    await visit("/c/bug/edit/images");

    assert
      .dom("[data-name='subcategory_list_style']")
      .doesNotExist("subcategory list style isn't visible by default");

    await formKit().field("show_subcategory_list").toggle();

    assert
      .dom("[data-name='subcategory_list_style']")
      .exists(
        "subcategory list style is shown if show subcategory list is checked"
      );

    await visit("/c/bug/edit/general");

    const categoryChooser = selectKit(
      ".edit-category-tab-general .category-chooser"
    );
    await categoryChooser.expand();
    await categoryChooser.selectRowByValue(3);

    await visit("/c/bug/edit/images");

    assert
      .dom("[data-name='show_subcategory_list']")
      .doesNotExist("show subcategory list isn't visible for child categories");
    assert
      .dom("[data-name='subcategory_list_style']")
      .doesNotExist(
        "subcategory list style isn't visible for child categories"
      );
  });

  test("moderating and posting review groups save group ids with the new controls", async function (assert) {
    this.siteSettings.enable_new_select_controls = true;
    this.siteSettings.enable_category_group_moderation = true;
    const category = cloneJSON(fixturesByUrl["/c/1/show.json"]).category;
    category.category_setting = {
      ...category.category_setting,
      topic_posting_review_mode: "no_one_except",
    };
    pretender.get("/c/bug/find_by_slug.json", () => [
      200,
      { "Content-Type": "application/json" },
      { category },
    ]);

    await visit("/c/bug/edit/moderation");
    assert
      .dom(".select-kit.group-chooser")
      .doesNotExist("replaces the legacy group choosers");

    const moderating = dSelect(
      ".d-select-group:not(.posting-review-group-chooser)"
    );
    await moderating.selectByName("Trust Level 1");
    await moderating.close();
    const postingReview = dSelect(".d-select.posting-review-group-chooser");
    await postingReview.selectByName("Staff");
    await postingReview.close();
    await click(".d-floating-control-bar .btn-primary");

    const payload = latestCategorySavePayload();
    assert.deepEqual(payload.moderating_group_ids, [11]);
    assert.deepEqual(payload.topic_posting_review_group_ids, [3]);
  });

  ["topic", "reply"].forEach((type) => {
    test(`picks who needs ${type} approval with the new controls`, async function (assert) {
      this.siteSettings.enable_new_select_controls = true;
      const field = `[data-name="category_setting.${type}_posting_review_mode"]`;
      const category = cloneJSON(fixturesByUrl["/c/1/show.json"]).category;
      category.category_setting = {
        ...category.category_setting,
        topic_posting_review_mode: "no_one",
        reply_posting_review_mode: "no_one",
      };
      pretender.get("/c/bug/find_by_slug.json", () => [
        200,
        { "Content-Type": "application/json" },
        { category },
      ]);

      await visit("/c/bug/edit/moderation");

      const mode = `${field} .d-select`;
      assert
        .dSelect(mode)
        .hasLabel(i18n("category.posting_review_modes.no_one"));
      assert
        .dom(mode)
        .hasAria(
          "labelledby",
          new RegExp(`\\b${document.querySelector(`${field} label`).id}\\b`)
        );

      await dSelect(mode).select("everyone_except");
      const groups = dSelect(".d-select.posting-review-group-chooser");
      await groups.open();
      assert.dSelect(groups).hasNoOption(4, "anonymous users can't be picked");
      await groups.selectByName("Staff");
      await groups.close();
      await click(".d-floating-control-bar .btn-primary");

      let payload = latestCategorySavePayload();
      assert.strictEqual(
        payload.category_setting_attributes[`${type}_posting_review_mode`],
        "everyone_except"
      );
      assert.deepEqual(payload[`${type}_posting_review_group_ids`], [3]);

      await dSelect(mode).select("everyone");
      assert
        .dom(".posting-review-group-chooser")
        .doesNotExist("the mode needs no groups");
      await click(".d-floating-control-bar .btn-primary");

      payload = latestCategorySavePayload();
      assert.strictEqual(
        payload.category_setting_attributes[`${type}_posting_review_mode`],
        "everyone"
      );
      assert.deepEqual(
        payload[`${type}_posting_review_group_ids`],
        [],
        "the groups of the old mode are dropped"
      );
    });
  });

  test("restricting access saves the picked groups with the new controls", async function (assert) {
    this.siteSettings.enable_new_select_controls = true;

    await visit("/c/bug/edit");
    await click("input.form-kit__control-radio[value='group_restricted']");
    const access = dSelect(".d-select-group");
    await access.open();
    assert.dSelect(access).hasNoOption(0, "everyone isn't offered");
    await access.selectByName("Staff");
    await access.close();
    await click(".d-floating-control-bar .btn-primary");

    assert.deepEqual(
      latestCategorySavePayload().permissions,
      { staff: 1 },
      "the picked group gets full access"
    );
  });
});

acceptance(
  "Category Edit - parent category permission inheritance",
  function (needs) {
    needs.user();
    needs.pretender((server, helper) => {
      // Sub-category with only moderator permissions
      server.get("/c/restricted-group/find_by_slug.json", () =>
        helper.response(200, {
          category: {
            id: 2481,
            name: "restricted-group",
            color: "e9dd00",
            text_color: "000000",
            style_type: "square",
            slug: "restricted-group",
            read_restricted: true,
            can_edit: true,
            permission: 1,
            available_groups: ["admins", "moderators", "staff", "custom_group"],
            group_permissions: [
              { permission_type: 1, group_name: "moderators", group_id: 2 },
            ],
            custom_fields: {},
            category_types: {
              discussion: {
                id: "discussion",
                name: "Discussion",
                configuration_schema: {},
              },
            },
            available_category_types: [
              {
                id: "support",
                name: "Support",
                configuration_schema: {},
              },
            ],
          },
        })
      );

      // Parent with moderators + custom_group permissions
      server.get("/c/3/show.json", () =>
        helper.response(200, {
          category: {
            id: 3,
            name: "meta",
            color: "aaaaaa",
            text_color: "FFFFFF",
            slug: "meta",
            read_restricted: true,
            available_groups: ["admins", "staff"],
            group_permissions: [
              { permission_type: 1, group_name: "moderators", group_id: 2 },
              { permission_type: 1, group_name: "custom_group", group_id: 4 },
            ],
            category_types: {
              discussion: {
                id: "discussion",
                name: "Discussion",
                configuration_schema: {},
              },
            },
            available_category_types: [
              {
                id: "support",
                name: "Support",
                configuration_schema: {},
              },
            ],
          },
        })
      );

      // Parent with only custom_group permissions
      server.get("/c/6/show.json", () =>
        helper.response(200, {
          category: {
            id: 6,
            name: "support",
            color: "b99",
            text_color: "FFFFFF",
            slug: "support",
            read_restricted: true,
            available_groups: ["admins", "moderators", "staff"],
            group_permissions: [
              { permission_type: 1, group_name: "custom_group", group_id: 4 },
            ],
            category_types: {
              support: {
                id: "support",
                name: "Support",
                configuration_schema: {},
              },
            },
            available_category_types: [
              {
                id: "support",
                name: "Support",
                configuration_schema: {},
              },
            ],
          },
        })
      );

      // Public parent (everyone full permissions)
      server.get("/c/4/show.json", () =>
        helper.response(200, {
          category: {
            id: 4,
            name: "faq",
            color: "33b",
            text_color: "FFFFFF",
            slug: "faq",
            read_restricted: false,
            available_groups: ["admins", "moderators", "staff"],
            group_permissions: [
              { permission_type: 1, group_name: "everyone", group_id: 0 },
            ],
            category_types: {
              support: {
                id: "support",
                name: "Support",
                configuration_schema: {},
              },
            },
            available_category_types: [
              {
                id: "support",
                name: "Support",
                configuration_schema: {},
              },
            ],
          },
        })
      );

      // The editor reads the admin payload of the category it edits
      server.get("/c/2482/show.json", () =>
        helper.response(200, { category: { id: 2482 } })
      );

      // Sub-category with partial permissions (everyone: read, staff: full)
      server.get("/c/partial-group/find_by_slug.json", () =>
        helper.response(200, {
          category: {
            id: 2482,
            name: "partial-group",
            color: "e9dd00",
            text_color: "000000",
            style_type: "square",
            slug: "partial-group",
            read_restricted: false,
            can_edit: true,
            permission: 1,
            available_groups: ["admins", "moderators", "custom_group"],
            group_permissions: [
              { permission_type: 3, group_name: "everyone", group_id: 0 },
              { permission_type: 1, group_name: "staff", group_id: 3 },
            ],
            custom_fields: {},
            category_types: {
              discussion: {
                id: "discussion",
                name: "Discussion",
                configuration_schema: {},
              },
            },
            available_category_types: [
              {
                id: "support",
                name: "Support",
                configuration_schema: {},
              },
            ],
          },
        })
      );
    });

    test("retains sub-category permissions when sub is more restrictive than new parent", async function (assert) {
      await visit("/c/restricted-group/edit/general");

      const categoryChooser = selectKit(".category-chooser");
      await categoryChooser.expand();
      await categoryChooser.selectRowByValue(3);

      await click(".d-floating-control-bar .btn-primary");

      const payload = latestCategorySavePayload();
      assert.deepEqual(payload.permissions, { moderators: 1 });
    });

    test("adopts parent permissions when parent is more restrictive than sub", async function (assert) {
      await visit("/c/restricted-group/edit/general");

      const categoryChooser = selectKit(".category-chooser");
      await categoryChooser.expand();
      await categoryChooser.selectRowByValue(6);

      await click(".d-floating-control-bar .btn-primary");

      const payload = latestCategorySavePayload();
      assert.deepEqual(payload.permissions, { custom_group: 1 });
    });

    test("retains sub-category permissions when changing to a public parent", async function (assert) {
      await visit("/c/restricted-group/edit/general");

      const categoryChooser = selectKit(".category-chooser");
      await categoryChooser.expand();
      await categoryChooser.selectRowByValue(4);

      await click(".d-floating-control-bar .btn-primary");

      const payload = latestCategorySavePayload();
      assert.deepEqual(payload.permissions, { moderators: 1 });
    });

    test("retains permissions when removing the parent from an existing sub-category", async function (assert) {
      await visit("/c/restricted-group/edit/general");

      const categoryChooser = selectKit(".category-chooser");
      await categoryChooser.expand();
      await categoryChooser.selectRowByValue(3);
      const clearButton = categoryChooser.clearButton();
      assert.true(Boolean(clearButton), "shows the clear button");
      await click(clearButton);

      await click(".d-floating-control-bar .btn-primary");

      const payload = latestCategorySavePayload();
      assert.deepEqual(payload.permissions, { moderators: 1 });
    });

    test("retains partial permissions (everyone=readonly + staff=full) when changing to a fully public parent", async function (assert) {
      await visit("/c/partial-group/edit/general");

      const categoryChooser = selectKit(".category-chooser");
      await categoryChooser.expand();
      await categoryChooser.selectRowByValue(4);

      await click(".d-floating-control-bar .btn-primary");

      const payload = latestCategorySavePayload();
      assert.deepEqual(payload.permissions, { everyone: 3, staff: 1 });
    });

    test("adopts private parent permissions when sub has partial public permissions", async function (assert) {
      await visit("/c/partial-group/edit/general");

      const categoryChooser = selectKit(".category-chooser");
      await categoryChooser.expand();
      await categoryChooser.selectRowByValue(6);

      await click(".d-floating-control-bar .btn-primary");

      const payload = latestCategorySavePayload();
      assert.deepEqual(payload.permissions, { custom_group: 1 });
    });
  }
);

acceptance("Category Edit - no permission to edit", function (needs) {
  needs.user();
  needs.pretender((server, helper) => {
    server.get("/c/bug/find_by_slug.json", () => {
      return helper.response(200, {
        category: {
          id: 1,
          name: "bug",
          color: "e9dd00",
          text_color: "000000",
          slug: "bug",
          can_edit: false,
        },
      });
    });
  });

  test("returns 404", async function (assert) {
    await visit("/c/bug/edit");
    assert.strictEqual(currentURL(), "/404");
  });
});

function seededCategory(overrides) {
  const category = cloneJSON(fixturesByUrl["/c/1/show.json"]).category;
  return { ...category, can_edit: true, ...overrides };
}

acceptance("Category Edit - appearance colors", function (needs) {
  needs.user({ admin: true });
  needs.pretender((server, helper) => {
    server.get("/c/bug/find_by_slug.json", () =>
      helper.response(200, {
        category: seededCategory({
          style_type: "emoji",
          emoji: "wave",
          color: "123456",
        }),
      })
    );
  });

  test("keeps category and text swatches in separate palette menus", async function (assert) {
    await visit("/c/bug/edit/images");
    assert
      .dom(".form-kit__control-color-swatch")
      .doesNotExist("hides swatches until a palette opens");

    await click("#control-color .form-kit__control-color-swatches-btn");
    assert
      .dom(".form-kit__control-color-swatch.is-used")
      .exists("marks colors used by other categories");
    assert
      .dom(".form-kit__control-color-edit-presets")
      .exists("admins can edit the category palette");
    await click(".form-kit__control-color-swatch.is-used");

    await click("#control-text_color .form-kit__control-color-swatches-btn");
    assert
      .dom(".form-kit__control-color-swatch")
      .exists({ count: 2 }, "offers the two text color presets");
    assert
      .dom(".form-kit__control-color-edit-presets")
      .doesNotExist("the text presets are fixed");
  });

  test("changes an emoji category's color without changing its style", async function (assert) {
    await visit("/c/bug/edit/images");
    assert.strictEqual(
      formKit().field("color").value(),
      "123456",
      "shows the saved color"
    );

    await formKit().field("color").fillIn("BADA55");
    await click("#save-category");

    const { color, style_type, emoji } = latestCategorySavePayload();
    assert.deepEqual(
      { color, style_type, emoji },
      { color: "bada55", style_type: "emoji", emoji: "wave" },
      "saves the new color alongside the original emoji"
    );
  });

  test("changing the category color preserves a manually selected text color", async function (assert) {
    await visit("/c/bug/edit/images");
    await formKit().field("text_color").select("000000");
    await formKit().field("color").fillIn("AA0000");
    await click("#save-category");

    assert.strictEqual(
      latestCategorySavePayload().text_color,
      "000000",
      "saves the chosen text color even when automatic contrast would select white"
    );
  });

  test("shows invalid colors on Appearance until corrected", async function (assert) {
    await visit("/c/bug/edit/images");
    await formKit().field("color").fillIn("abcde");
    await click(".edit-category-general a");
    await click("#save-category");
    assert.strictEqual(
      currentURL(),
      "/c/bug/edit/images",
      "the URL follows the tab with the invalid color"
    );
    assert
      .dom("#control-color .form-kit__errors")
      .hasText(
        i18n("category.color_validations.incorrect_length"),
        "reports the error beside the color field"
      );

    await formKit().field("color").fillIn("abcdef");
    assert
      .dom("#control-color .form-kit__errors")
      .doesNotExist("clears the error after correction");
  });
});

acceptance("Category Edit - resetting selects to default", function (needs) {
  needs.user();
  needs.pretender((server, helper) => {
    server.get("/c/bug/find_by_slug.json", () =>
      helper.response(200, {
        category: seededCategory({
          default_view: "top",
          sort_order: "views",
          sort_ascending: false,
        }),
      })
    );
  });

  test("sends null for cleared selects instead of dropping them", async function (assert) {
    await visit("/c/bug/edit/images");

    assert.strictEqual(
      formKit().field("default_view").value(),
      "top",
      "seeds the default view"
    );
    assert.strictEqual(
      formKit().field("sort_order").value(),
      "views",
      "seeds the sort order"
    );
    assert.strictEqual(
      formKit().field("sort_ascending").value(),
      "false",
      "seeds the sort direction"
    );

    await formKit().field("default_view").select(NO_VALUE_OPTION);
    await formKit().field("sort_order").select(NO_VALUE_OPTION);

    assert
      .dom("[data-name='sort_ascending']")
      .doesNotExist("hides the sort direction once the sort order is cleared");

    await click(".d-floating-control-bar .btn-primary");

    const payload = latestCategorySavePayload();

    assert.strictEqual(payload.default_view, null, "clears the default view");
    assert.strictEqual(payload.sort_order, null, "clears the sort order");
    assert.strictEqual(
      payload.sort_ascending,
      null,
      "clears the sort direction alongside the sort order"
    );
  });
});

acceptance(
  "Category Edit - sort order stored outside the core list",
  function (needs) {
    needs.user();
    needs.pretender((server, helper) => {
      server.get("/c/bug/find_by_slug.json", () =>
        helper.response(200, {
          category: seededCategory({ sort_order: "votes" }),
        })
      );
    });

    test("renders the stored value, and can clear it", async function (assert) {
      await visit("/c/bug/edit/images");

      assert
        .dnativeselect("[data-name='sort_order'] .d-native-select")
        .hasSelectedOption(
          { value: "votes", label: "votes" },
          "renders and selects a stored value the core list doesn't provide"
        );

      await formKit().field("sort_order").select(NO_VALUE_OPTION);
      await click(".d-floating-control-bar .btn-primary");

      assert.strictEqual(
        latestCategorySavePayload().sort_order,
        null,
        "clears the stored value"
      );
    });
  }
);

acceptance("Category Edit - emoji disabled", function (needs) {
  needs.user();
  needs.settings({ enable_emoji: false });
  needs.pretender((server, helper) => {
    server.get("/c/bug/find_by_slug.json", () =>
      helper.response(200, {
        category: seededCategory({ style_type: "emoji", emoji: "wave" }),
      })
    );
  });

  test("hides the emoji style and shows emoji categories as square", async function (assert) {
    await visit("/c/bug/edit/general");

    assert.dom(".category-name-style__square").exists("previews a square");
    await click(".category-style-trigger");
    assert.dom("[data-d-tab='emoji']").doesNotExist("hides the emoji style");
    assert.dom("[data-d-tab='square']").hasAria("selected", "true");
    await click(".category-style-trigger");
    await fillIn("input.category-name", "Renamed");
    await click("#save-category");
    const { style_type, emoji } = latestCategorySavePayload();
    assert.deepEqual(
      { style_type, emoji },
      { style_type: "emoji", emoji: "wave" },
      "renaming preserves the stored emoji while emoji are disabled"
    );
  });
});

acceptance("Category Edit - saved value types", function (needs) {
  needs.user();

  const discussionType = {
    id: "discussion",
    name: "Discussion",
    configuration_schema: {},
  };

  let seed, failSave;

  needs.hooks.beforeEach(() => {
    seed = {};
    failSave = false;
  });

  needs.pretender((server, helper) => {
    server.get("/c/bug/find_by_slug.json", () =>
      helper.response(200, {
        category: seededCategory({
          sort_order: "views",
          category_types: { discussion: discussionType },
          ...seed,
        }),
      })
    );

    server.put("/categories/:id", () => {
      if (failSave) {
        return helper.response(422, { errors: ["Something went wrong"] });
      }
      return helper.response(200, {
        success: "OK",
        category: seededCategory({
          sort_order: "views",
          category_types: { discussion: discussionType },
        }),
      });
    });
  });

  test("saves the sort direction as a boolean", async function (assert) {
    seed = { sort_ascending: false };

    await visit("/c/bug/edit/images");
    await formKit().field("sort_ascending").select("true");
    await click(".d-floating-control-bar .btn-primary");

    assert.true(
      latestCategorySavePayload().sort_ascending,
      "sends true, not the string the select reports"
    );
    assert.dom(".dialog-body").doesNotExist("the save succeeds");
  });

  test("saves a descending sort direction as false", async function (assert) {
    seed = { sort_ascending: true };

    await visit("/c/bug/edit/images");
    await formKit().field("sort_ascending").select("false");
    await click(".d-floating-control-bar .btn-primary");

    assert.false(
      latestCategorySavePayload().sort_ascending,
      "sends false, not the string the select reports"
    );
    assert.dom(".dialog-body").doesNotExist("the save succeeds");
  });

  test("saves the search priority as a number", async function (assert) {
    seed = { search_priority: 0 };

    await visit("/c/bug/edit/settings");
    await formKit().field("search_priority").select(1);
    await click(".d-floating-control-bar .btn-primary");

    assert.strictEqual(
      latestCategorySavePayload().search_priority,
      1,
      "sends the number, not the string the select reports"
    );
    assert.dom(".dialog-body").doesNotExist("the save succeeds");
  });

  test("saves a zero search priority as 0", async function (assert) {
    seed = { search_priority: 2 };

    await visit("/c/bug/edit/settings");
    await formKit().field("search_priority").select(0);
    await click(".d-floating-control-bar .btn-primary");

    assert.strictEqual(
      latestCategorySavePayload().search_priority,
      0,
      "sends 0, not the string the select reports"
    );
    assert.dom(".dialog-body").doesNotExist("the save succeeds");
  });

  test("keeps the category's types when the save fails", async function (assert) {
    failSave = true;

    await visit("/c/bug/edit/general");
    const model = this.owner.lookup("controller:edit-category/tabs").model;
    const typesBefore = cloneJSON(model.category_types);

    await fillIn("input.category-name", "renamed");
    await click(".d-floating-control-bar .btn-primary");

    assert.deepEqual(
      latestCategorySavePayload().category_types,
      ["discussion"],
      "still sends the selected type ids"
    );
    assert.deepEqual(
      typesBefore,
      { discussion: discussionType },
      "the category starts with its type map"
    );
    assert.deepEqual(
      cloneJSON(model.category_types),
      typesBefore,
      "the category keeps its type map instead of the request's id list"
    );
  });
});

acceptance("Category Edit - deleting", function (needs) {
  needs.user();

  let deleteRequests;

  needs.hooks.beforeEach(() => (deleteRequests = []));

  needs.pretender((server, helper) => {
    server.delete("/categories/:id", (request) => {
      deleteRequests.push(request.params.id);
      return helper.response(200, { success: "OK" });
    });
  });

  test("deletes the category and returns to the categories list", async function (assert) {
    await visit("/c/testing/edit/settings");
    await click(".edit-category__delete-actions .btn-danger");
    await click(".dialog-footer .btn-danger");

    assert.deepEqual(deleteRequests, ["11"], "deletes the category by id");
    assert.strictEqual(currentURL(), "/categories");
  });

  test("cancelling the confirmation keeps the category", async function (assert) {
    await visit("/c/testing/edit/settings");
    await click(".edit-category__delete-actions .btn-danger");
    await click(".dialog-footer .btn-default");

    assert.deepEqual(deleteRequests, [], "does not delete the category");
    assert.strictEqual(currentURL(), "/c/testing/edit/settings");
  });
});
