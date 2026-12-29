import {
  blur,
  click,
  currentURL,
  fillIn,
  find,
  settled,
  triggerEvent,
  visit,
} from "@ember/test-helpers";
import { test } from "qunit";
import sinon from "sinon";
import { AUTO_GROUPS, CATEGORY_TEXT_COLORS } from "discourse/lib/constants";
import { cloneJSON } from "discourse/lib/object";
import { registerOnBeforeCategoryTypesChange } from "discourse/lib/on-before-category-types-change";
import DiscourseURL from "discourse/lib/url";
import PermissionType from "discourse/models/permission-type";
import pretender, {
  fixturesByUrl,
  response,
} from "discourse/tests/helpers/create-pretender";
import formKit from "discourse/tests/helpers/form-kit-helper";
import {
  acceptance,
  updateCurrentUser,
} from "discourse/tests/helpers/qunit-helpers";
import selectKit from "discourse/tests/helpers/select-kit-helper";
import dSelect from "discourse/tests/helpers/ui-kit/select/d-select-helper";
import { i18n } from "discourse-i18n";

function previewColor() {
  return getComputedStyle(find(".d-name-style-input__preview"))
    .getPropertyValue("--d-name-style-input-color")
    .trim();
}

function latestCategorySavePayload() {
  const request = pretender.handledRequests.findLast(
    ({ method, url }) => method === "POST" && url === "/categories"
  );
  return JSON.parse(request.requestBody);
}

acceptance("New category access for moderators", function (needs) {
  needs.user({ moderator: true, admin: false, trust_level: 1 });

  test("Prevents access when moderator cannot create categories", async function (assert) {
    await visit("/new-category");
    assert.strictEqual(currentURL(), "/404");
  });

  test("Authorizes access when moderator can create categories", async function (assert) {
    updateCurrentUser({ can_create_category: true });
    await visit("/new-category");

    assert.strictEqual(
      currentURL(),
      "/new-category/general",
      "it allows access to new category"
    );
  });
});

acceptance("New category access for non authorized users", function () {
  test("Prevents access when not signed in", async function (assert) {
    await visit("/new-category");
    assert.strictEqual(currentURL(), "/404");
  });
});

acceptance("Category New", function (needs) {
  needs.user({ can_create_category: true });

  test("Creating a new category", async function (assert) {
    await visit("/new-category");

    assert.dom(".category-style-trigger").exists();
    assert.dom(".category-breadcrumb").doesNotExist();

    await fillIn("input.category-name", "testing");
    assert.dom("input.category-name").hasValue("testing");

    await click(".category-show-advanced-tabs-toggle");

    assert
      .dom(".edit-category-topic-template")
      .exists("it can switch to the topic template tab");

    assert.dom(".edit-category-tags").exists("it can switch to the tags tab");
    await click(".edit-category-tags a");
    await click(".add-required-tag-group");

    await formKit().field("required_tag_groups.0.name").select("TagGroup1");

    await click(".d-floating-control-bar .btn-primary");

    assert.strictEqual(
      currentURL(),
      "/c/testing/11",
      "it transitions to the new category's page"
    );

    const allCategoriesLink = ".empty-state__cta a[href='/categories']";
    assert
      .dom(allCategoriesLink)
      .hasText(i18n("category.all"), "the empty state offers All categories");
    await click(allCategoriesLink);
    assert.strictEqual(
      currentURL(),
      "/categories",
      "it opens the category directory"
    );

    await visit("/c/testing/edit/tags");

    assert.strictEqual(
      formKit().field("required_tag_groups.0.name").value(),
      "TagGroup1",
      "shows saved required tag group"
    );

    assert.dom(".d-page-header__title").hasText(
      i18n("category.edit_dialog_title", {
        categoryName: "testing",
      })
    );

    await click(".edit-category-security a");
    assert
      .dom(".permission-row button.reply-toggle")
      .exists("it can switch to the security tab");

    await click(".edit-category-settings a");
    assert
      .form()
      .field("search_priority")
      .exists("it can switch to the settings tab");
  });

  test("Keeps the save button busy while redirecting to the new category", async function (assert) {
    const category = cloneJSON(fixturesByUrl["/c/11/show.json"]).category;
    category.category_types.support = category.available_category_types[0];
    pretender.post("/categories", () => response({ category }));
    const redirectAbsolute = sinon.stub(DiscourseURL, "redirectAbsolute");

    await visit("/new-category");
    await fillIn("input.category-name", "testing");
    await click("#save-category");
    document.querySelector("#save-category").click();
    await settled();

    assert.true(redirectAbsolute.calledWith("/c/testing/11"));
    assert.dom("#save-category").isDisabled();
    assert.strictEqual(
      pretender.handledRequests.filter(
        ({ method, url }) => method === "POST" && url === "/categories"
      ).length,
      1
    );
  });

  test("Specifying a parent category", async function (assert) {
    await visit("/new-category");

    await fillIn("input.category-name", "testing");

    const categorySelector = selectKit(".category-chooser");
    await categorySelector.expand();
    await categorySelector.selectRowByValue(6); // 6 is support category's id

    assert
      .dom("input.category-name")
      .hasValue("testing", "it doesn't clear out the rest of the form fields");
    assert.strictEqual(categorySelector.header().value(), "6");
  });
});

acceptance("Category type setup page", function (needs) {
  needs.user({ admin: true, can_create_category: true });
  needs.settings({ category_colors: "BB9999|123456|abc|abcdef|E45735" });
  needs.pretender((server, helper) => {
    server.get("/categories/types", () => {
      return helper.response(200, {
        types: [
          {
            id: "discussion",
            name: "Discussion",
            title: "discussion",
            icon: "memo",
            svg_icon: "paragraph",
            description: "General discussion",
            configuration_schema: {},
            available: true,
          },
          {
            id: "support",
            name: "Support",
            title: "support",
            icon: "person_raising_hand",
            svg_icon: "circle-question",
            description: "Q&A support",
            configuration_schema: {
              general_category_settings: [
                { key: "name", default: "Support" },
                { key: "style_type", default: "emoji" },
                { key: "emoji", default: "red_question_mark" },
              ],
            },
            available: true,
          },
          {
            id: "ideas",
            name: "Ideas",
            title: "ideas",
            icon: "bulb",
            description: "Share ideas",
            configuration_schema: {
              general_category_settings: [
                {
                  key: "permissions",
                  default: {
                    [AUTO_GROUPS.everyone.id]: PermissionType.CREATE_POST,
                    [AUTO_GROUPS.staff.id]: PermissionType.FULL,
                  },
                },
              ],
            },
            available: true,
          },
          {
            id: "events",
            name: "Events",
            title: "events",
            svg_icon: "calendar-days",
            configuration_schema: {},
            available: true,
          },
        ],
        counts: {
          discussion: 1,
          support: 0,
          ideas: 1,
          events: 0,
        },
        name_conflicts: { support: [null], ideas: [6] },
      });
    });
  });

  function setCardColor(type, color) {
    find(
      `.--category-type-${type} .category-type-cards__card-icon`
    ).style.color = color;
  }

  test("Picking a type card on the setup page opens the new category form", async function (assert) {
    await visit("/new-category");
    assert.strictEqual(currentURL(), "/new-category/setup");
    assert.dom(".category-type-cards__card").exists({ count: 4 });
    assert.dom(".category-type-cards__card-name").exists();

    await click(
      ".--category-type-discussion .category-type-cards__card-select"
    );
    assert.strictEqual(currentURL(), "/new-category/general");
    assert
      .dom("input.category-name")
      .hasValue("Discussion", "uses the type name even if the type is in use");
  });

  test("only suggests names available under the selected parent", async function (assert) {
    await visit("/new-category");
    await click(".--category-type-support .category-type-cards__card-select");
    assert
      .dom("input.category-name")
      .hasValue("", "the existing top-level support category takes the name");

    const parent = selectKit(".category-chooser");
    await parent.expand();
    await parent.selectRowByValue(6);
    assert
      .dom("input.category-name")
      .hasValue("Support", "the name is available under a different parent");

    await click(".category-show-advanced-tabs-toggle");
    await click(".category-type-selector");
    await click(".category-type-selector__result.--category-type-ideas");
    assert
      .dom("input.category-name")
      .hasValue("", "the server reported an Ideas conflict under this parent");
  });

  test("changing the parent preserves an emoji picked before returning to the icon tab", async function (assert) {
    pretender.get("/svg-sprite/picker-search", () =>
      response({ icons: [{ id: "circle-question" }], has_more: false })
    );
    await visit("/new-category");
    await click(".--category-type-support .category-type-cards__card-select");
    await click(".category-style-trigger");
    await click("[data-d-tab='emoji']");
    await click(".emoji-picker__section [data-emoji='smiley_cat']");
    await click(".category-style-trigger");
    await click("[data-d-tab='icon']");
    await click(".category-style-trigger");

    const parent = selectKit(".category-chooser");
    await parent.expand();
    await parent.selectRowByValue(6);
    assert.dom("input.category-name").hasValue("Support");
    assert.dom(".category-style-trigger .d-icon-circle-question").exists();

    await click(".category-style-trigger");
    await click("[data-d-tab='emoji']");
    await click(".category-style-trigger");
    assert
      .dom(".category-style-trigger img.emoji")
      .hasAttribute("title", "smiley_cat");
  });

  test("type permissions apply to subsequent categories and survive a public parent", async function (assert) {
    await visit("/new-category");
    await click(".--category-type-ideas .category-type-cards__card-select");
    const parent = selectKit(".category-chooser");
    await parent.expand();
    await parent.selectRowByValue(6);
    await fillIn("input.category-name", "Suggestions");
    await click(".category-show-advanced-tabs-toggle");
    await click(".edit-category-security a");
    assert
      .dom('[data-group-name="everyone"] .reply-granted')
      .exists("everyone can reply");
    assert
      .dom('[data-group-name="everyone"] .create-granted')
      .doesNotExist("everyone cannot start topics");
    assert
      .dom('[data-group-name="staff"] .create-granted')
      .exists("staff can start topics");
    await click("#save-category");
    assert.deepEqual(
      latestCategorySavePayload().permissions,
      {
        everyone: PermissionType.CREATE_POST,
        staff: PermissionType.FULL,
      },
      "saves the permissions shown on the security tab"
    );
  });

  test("a restricted parent overrides the type defaults until removed", async function (assert) {
    pretender.get("/c/6/show.json", () =>
      response({
        category: {
          id: 6,
          name: "Support",
          slug: "support",
          read_restricted: true,
          available_groups: ["everyone"],
          group_permissions: [
            {
              group_id: AUTO_GROUPS.staff.id,
              group_name: "staff",
              permission_type: PermissionType.FULL,
            },
          ],
        },
      })
    );
    await visit("/new-category");
    await click(".--category-type-ideas .category-type-cards__card-select");
    const parent = selectKit(".category-chooser");
    await parent.expand();
    await parent.selectRowByValue(6);
    assert
      .dom(".group-chooser")
      .includesText("staff", "inherits staff-only access");
    await click(parent.clearButton());
    await click("#save-category");
    assert.deepEqual(
      latestCategorySavePayload().permissions,
      { everyone: PermissionType.CREATE_POST, staff: PermissionType.FULL },
      "removing the restricted parent restores the type defaults"
    );
  });

  test("adding and removing a type updates only unmodified permissions", async function (assert) {
    await visit("/new-category");
    await click(
      ".--category-type-discussion .category-type-cards__card-select"
    );
    await click(".category-show-advanced-tabs-toggle");
    await click(".category-type-selector");
    await click(".category-type-selector__result.--category-type-ideas");
    await click(".edit-category-security a");
    assert
      .dom('[data-group-name="staff"] .create-granted')
      .exists("adding the type applies its permissions");
    await click(".edit-category-general a");
    await click('.category-type-selector button[title="Ideas"]');
    await click(".edit-category-security a");
    assert
      .dom('[data-group-name="everyone"] .create-granted')
      .exists("removing the type restores public creation");
    await click('[data-group-name="everyone"] .reply-toggle');
    await click(".edit-category-general a");
    await click(".category-type-selector");
    await click(".category-type-selector__result.--category-type-ideas");
    const parent = selectKit(".category-chooser");
    await parent.expand();
    await parent.selectRowByValue(6);
    await click(parent.clearButton());
    await click("#save-category");
    assert.deepEqual(
      latestCategorySavePayload().permissions,
      {
        everyone: PermissionType.READONLY,
      },
      "manual permissions take precedence"
    );
  });

  test("the default name follows the most recently selected type", async function (assert) {
    await visit("/new-category");
    await click(
      ".--category-type-discussion .category-type-cards__card-select"
    );
    await click(".category-show-advanced-tabs-toggle");
    await click(".category-type-selector");
    await click(".category-type-selector__result.--category-type-ideas");
    assert
      .dom("input.category-name")
      .hasValue("Ideas", "adding a type replaces the default");

    await click('.category-type-selector button[title="Ideas"]');
    assert
      .dom("input.category-name")
      .hasValue(
        "Discussion",
        "removing the type restores the previous default"
      );
  });

  test("the new select controls pick and remove types, keeping discussion", async function (assert) {
    this.siteSettings.enable_new_select_controls = true;
    await visit("/new-category");
    await click(
      ".--category-type-discussion .category-type-cards__card-select"
    );
    await click(".category-show-advanced-tabs-toggle");

    const types = dSelect(".category-type-selector");
    assert
      .dSelect(types)
      .hasLockedValue("discussion", "the discussion type can't be removed");

    await types.open();
    assert
      .dom(types.optionDescriptionElement("ideas"))
      .hasText("Share ideas", "each type explains itself");
    assert
      .dom(".d-icon-circle-question", types.optionElement("support"))
      .exists("a type with an icon shows it");
    assert
      .dom("img.emoji[src*='bulb']", types.optionElement("ideas"))
      .exists("a type with only an emoji shows the emoji");
    await types.select("ideas");
    assert
      .dom("input.category-name")
      .hasValue("Ideas", "adding a type replaces the default");

    await types.remove("ideas");
    assert
      .dSelect(types)
      .hasChips(["discussion"], "removing the type leaves discussion");
    assert
      .dom("input.category-name")
      .hasValue(
        "Discussion",
        "removing the type restores the previous default"
      );
  });

  test("the new select controls keep the types when a change is vetoed", async function (assert) {
    this.siteSettings.enable_new_select_controls = true;
    registerOnBeforeCategoryTypesChange(() => false);
    await visit("/new-category");
    await click(
      ".--category-type-discussion .category-type-cards__card-select"
    );
    await click(".category-show-advanced-tabs-toggle");

    const types = dSelect(".category-type-selector");
    await types.open();
    await types.select("ideas");

    assert
      .dSelect(types)
      .hasChips(["discussion"], "the vetoed type isn't added");
    assert
      .dom("input.category-name")
      .hasValue("Discussion", "the defaults stay as they were");
  });

  test("the icon and color follow the selected card through to save", async function (assert) {
    await visit("/new-category");
    setCardColor("discussion", "#145483");
    setCardColor("support", "#98DCA8");
    await click(
      ".--category-type-discussion .category-type-cards__card-select"
    );
    assert
      .dom(".category-style-trigger .d-icon-paragraph")
      .exists("previews the Discussion icon");
    assert.strictEqual(previewColor(), "#145483", "uses the Discussion accent");

    await click(".category-show-advanced-tabs-toggle");
    await click(".category-type-selector");
    await click(".category-type-selector__result.--category-type-support");
    assert
      .dom(".category-style-trigger .d-icon-circle-question")
      .exists("uses the card icon ahead of the configured emoji");
    assert.strictEqual(
      previewColor(),
      "#98DCA8",
      "updates to the Support accent"
    );
    await fillIn("input.category-name", "Help");
    await click("#save-category");
    const { icon, style_type, color, text_color } = latestCategorySavePayload();
    assert.deepEqual(
      { icon, style_type, color, text_color },
      {
        icon: "circle-question",
        style_type: "icon",
        color: "98DCA8",
        text_color: "000000",
      },
      "saves the card style with contrasting text"
    );
  });

  test("a chosen icon survives adding and removing a type with the same icon", async function (assert) {
    pretender.get("/svg-sprite/picker-search", () =>
      response({ icons: [{ id: "calendar-days" }], has_more: false })
    );
    await visit("/new-category");
    setCardColor("discussion", "#145483");
    setCardColor("events", "#E45735");
    await click(
      ".--category-type-discussion .category-type-cards__card-select"
    );
    await click(".category-style-trigger");
    await click(".category-style-content [data-icon-id='calendar-days']");
    await click(".category-style-trigger");

    await click(".category-show-advanced-tabs-toggle");
    await click(".category-type-selector");
    await click(".category-type-selector__result.--category-type-events");
    assert.dom("input.category-name").hasValue("Events");
    assert.strictEqual(previewColor(), "#E45735");

    await click('.category-type-selector button[title="Events"]');
    assert.dom(".category-style-trigger .d-icon-calendar-days").exists();
    assert.dom("input.category-name").hasValue("Discussion");
    assert.strictEqual(previewColor(), "#145483");

    await click("#save-category");
    const { icon, style_type } = latestCategorySavePayload();
    assert.deepEqual(
      { icon, style_type },
      { icon: "calendar-days", style_type: "icon" }
    );
  });

  test("a chosen swatch survives adding and removing a type with the same accent", async function (assert) {
    pretender.get("/svg-sprite/picker-search", () =>
      response({ icons: [{ id: "paragraph" }], has_more: false })
    );
    await visit("/new-category");
    setCardColor("discussion", "#98DCA8");
    setCardColor("events", "#E45735");
    await click(
      ".--category-type-discussion .category-type-cards__card-select"
    );
    await click(".category-style-trigger");
    await click(".form-kit__control-color-swatches-btn");
    await click('.form-kit__control-color-swatch[data-color="E45735"]');
    await click(".category-style-trigger");

    await click(".category-show-advanced-tabs-toggle");
    await click(".category-type-selector");
    await click(".category-type-selector__result.--category-type-events");
    await click('.category-type-selector button[title="Events"]');
    assert.strictEqual(previewColor(), "#E45735");

    await click("#save-category");
    const { color, text_color } = latestCategorySavePayload();
    assert.deepEqual(
      { color, text_color },
      { color: "E45735", text_color: "FFFFFF" },
      "saves the chosen swatch and its contrasting text color"
    );
  });

  test("a manually chosen foreground survives type changes while the background follows the type", async function (assert) {
    await visit("/new-category");
    setCardColor("discussion", "#145483");
    setCardColor("ideas", "#E7C300");
    await click(
      ".--category-type-discussion .category-type-cards__card-select"
    );
    await click(".category-show-advanced-tabs-toggle");
    await click(".edit-category-images a");
    await formKit().field("text_color").select("000000");
    assert.strictEqual(formKit().field("text_color").value(), "000000");
    await click(".edit-category-general a");
    await click(".category-type-selector");
    await click(".category-type-selector__result.--category-type-ideas");
    assert.strictEqual(previewColor(), "#E7C300");
    await click('.category-type-selector button[title="Ideas"]');
    assert.strictEqual(previewColor(), "#145483");

    await click("#save-category");
    const { color, text_color } = latestCategorySavePayload();
    assert.deepEqual(
      { color, text_color },
      { color: "145483", text_color: "000000" }
    );
  });

  test("types sharing an accent get distinct defaults and can fall back to emoji", async function (assert) {
    await visit("/new-category");
    setCardColor("discussion", "#145483");
    setCardColor("ideas", "#145483");
    setCardColor("support", "#98DCA8");
    await click(".--category-type-ideas .category-type-cards__card-select");
    assert
      .dom(".category-style-trigger img.emoji")
      .hasAttribute(
        "title",
        "bulb",
        "uses the card emoji when there is no SVG icon"
      );
    assert.strictEqual(
      previewColor(),
      "#123456",
      "skips the shared accent and the existing short hex color b99"
    );
  });

  test("a custom emoji and color survive a type change while the name updates", async function (assert) {
    await visit("/new-category");
    setCardColor("discussion", "#145483");
    await click(".--category-type-ideas .category-type-cards__card-select");
    await click(".category-style-trigger");
    assert
      .dom(".category-style-content input[name=color]")
      .doesNotExist("the emoji picker only selects an emoji");
    await click(".emoji-picker__section [data-emoji='smiley_cat']");
    await click(".category-show-advanced-tabs-toggle");
    await click(".edit-category-images a");
    await formKit().field("color").fillIn("AB5F97");
    await click(".edit-category-general a");
    await click('.category-type-selector button[title="Ideas"]');
    assert
      .dom(".category-style-trigger img.emoji")
      .hasAttribute("title", "smiley_cat", "keeps the selected emoji");
    assert.strictEqual(previewColor(), "#ab5f97", "keeps the custom color");
    assert
      .dom("input.category-name")
      .hasValue("Discussion", "the name still follows the type");

    await click(".d-floating-control-bar .btn-default");
    await click('.category-type-selector button[title="Ideas"]');
    assert
      .dom(".category-style-trigger .d-icon-paragraph")
      .exists("reset restores automatic styles");
    assert.strictEqual(
      previewColor(),
      "#145483",
      "reset restores automatic colors"
    );
  });

  test("switching types preserves a custom name", async function (assert) {
    await visit("/new-category");
    await click(".--category-type-ideas .category-type-cards__card-select");
    await fillIn("input.category-name", "Feature requests");
    await click(".category-show-advanced-tabs-toggle");
    await click('.category-type-selector button[title="Ideas"]');
    assert
      .dom("input.category-name")
      .hasValue("Feature requests", "keeps the name entered by the user");
  });

  test("a manual name that matches a later type stays manual until reset", async function (assert) {
    await visit("/new-category");
    await click(
      ".--category-type-discussion .category-type-cards__card-select"
    );
    await fillIn("input.category-name", "Ideas");
    await click(".category-show-advanced-tabs-toggle");
    await click(".category-type-selector");
    await click(".category-type-selector__result.--category-type-ideas");
    await click(".edit-category-security a");
    await click(".edit-category-general a");
    await click('.category-type-selector button[title="Ideas"]');
    assert.dom("input.category-name").hasValue("Ideas");

    await click(".d-floating-control-bar .btn-default");
    assert.dom("input.category-name").hasValue("Discussion");
    await click(".category-type-selector");
    await click(".category-type-selector__result.--category-type-ideas");
    assert.dom("input.category-name").hasValue("Ideas");
  });

  test("a taken name leaves the field ready for the next default", async function (assert) {
    await visit("/new-category");
    await click(".--category-type-ideas .category-type-cards__card-select");
    await click(".category-show-advanced-tabs-toggle");
    await click(".category-type-selector");
    await click(".category-type-selector__result.--category-type-support");
    assert
      .dom("input.category-name")
      .hasValue("", "clears the old default when the new name is taken");

    await click('.category-type-selector button[title="Support"]');
    assert
      .dom("input.category-name")
      .hasValue("Ideas", "can suggest a name again after a conflict");
  });
});

acceptance("Category color", function (needs) {
  needs.user({ can_create_category: true });
  needs.settings({ category_colors: "245A73" });

  needs.pretender((server, helper) => {
    server.get("/svg-sprite/picker-search", () =>
      helper.response({ icons: [{ id: "anchor" }], has_more: false })
    );
  });

  test("Badge preview follows the color and text color follows its contrast", async function (assert) {
    await visit("/new-category");
    await click(".category-style-trigger");
    await click("[data-d-tab='square']");
    assert.strictEqual(
      previewColor(),
      "#245A73",
      "starts with an unused palette color"
    );
    await click(".category-style-trigger");

    await click(".category-show-advanced-tabs-toggle");
    await click(".edit-category-images a");
    assert.strictEqual(
      formKit().field("text_color").value(),
      CATEGORY_TEXT_COLORS[0].toLowerCase(),
      "has the default text color, shown in lowercase"
    );

    await click(".edit-category-general a");
    await click(".category-style-trigger");
    await fillIn(".category-style-content input[name=color]", "0F0");
    assert.strictEqual(previewColor(), "#00ff00", "typed hex is lowercased");
    await click(".category-style-trigger");

    await click(".edit-category-images a");
    assert.strictEqual(
      formKit().field("color").value(),
      "0f0",
      "Appearance shows the square color set in the style picker"
    );
    assert.strictEqual(
      formKit().field("text_color").value(),
      CATEGORY_TEXT_COLORS[1],
      "sets the contrast text color"
    );
    await formKit().field("color").select("245A73");
    assert.strictEqual(
      formKit().field("text_color").value(),
      "ffffff",
      "choosing a dark swatch on Appearance updates the text color"
    );
    await click(".edit-category-general a");
    assert.strictEqual(
      previewColor(),
      "#245A73",
      "the preview uses the Appearance color"
    );
  });

  test("changing the background respects a manual foreground until reset", async function (assert) {
    await visit("/new-category");
    await click(".category-show-advanced-tabs-toggle");
    await click(".edit-category-images a");
    await formKit().field("text_color").select("000000");
    await click(".edit-category-general a");
    await click(".category-style-trigger");
    await fillIn(".category-style-content input[name=color]", "123456");
    await click(".category-style-trigger");
    await click(".edit-category-images a");
    assert.strictEqual(formKit().field("text_color").value(), "000000");

    await click(".d-floating-control-bar .btn-default");
    await click(".edit-category-general a");
    await click(".category-style-trigger");
    await fillIn(".category-style-content input[name=color]", "FFFFFF");
    await click(".category-style-trigger");
    await click(".edit-category-images a");
    assert.strictEqual(
      formKit().field("text_color").value(),
      "000000",
      "reset restores automatic contrast"
    );
  });

  test("selects an icon and changes its color in one visit to the picker", async function (assert) {
    await visit("/new-category");
    await fillIn("input.category-name", "Harbor");
    await click(".category-style-trigger");
    await click(".category-style-content [data-icon-id='anchor']");

    assert
      .dom(".category-style-trigger .d-icon-anchor")
      .exists("previews the selected icon");
    await fillIn(".category-style-content input[name=color]", "245A73");
    assert.strictEqual(previewColor(), "#245a73", "previews the new color");
    await triggerEvent("input.category-name", "pointerdown");
    assert
      .dom(".category-style-content")
      .doesNotExist("clicking outside closes the picker");
    assert.dom("input.category-name").hasValue("Harbor");
    await click("#save-category");
    const { name, icon, color, style_type } = latestCategorySavePayload();
    assert.deepEqual(
      { name, icon, color, style_type },
      { name: "Harbor", icon: "anchor", color: "245a73", style_type: "icon" }
    );
  });

  test("validates hex on blur and after the picker closes", async function (assert) {
    await visit("/new-category");
    await fillIn("input.category-name", "Harbor");
    await click(".category-style-trigger");
    await click("[data-d-tab='square']");

    const hex = ".category-style-content input[name=color]";
    const inlineError = ".category-name-style__color .form-kit__errors";
    const rowError = "#control-style_type .form-kit__errors";
    const invalidHex = i18n("category.color_validations.non_hexdecimal");
    const fallbackColor = find(hex).value;
    await fillIn(hex, "ABZ");
    assert.dom(inlineError).doesNotExist("waits for the user to finish typing");
    assert.dom(hex).doesNotHaveAttribute("aria-invalid");
    await blur(hex);
    assert.dom(inlineError).hasText(invalidHex);
    assert.dom(hex).hasAria("describedby", find(inlineError).id);
    assert.dom(hex).hasAria("invalid", "true");
    await click(".category-style-trigger");
    await click("#save-category");
    assert.dom(rowError).hasText(invalidHex);

    await click(".category-style-trigger");
    await fillIn(hex, "A");
    assert
      .dom(rowError)
      .hasText(invalidHex, "keeps the submitted message stable while editing");
    await blur(hex);
    assert
      .dom(rowError)
      .hasText(i18n("category.color_validations.incorrect_length"));
    await fillIn(hex, "");
    assert
      .dom(inlineError)
      .doesNotExist("quietly allows replacing the entire value");
    await blur(hex);
    assert
      .dom(hex)
      .hasValue(fallbackColor, "restores the fallback when left empty");
    assert.dom(inlineError).doesNotExist();
    assert.dom(rowError).doesNotExist();
    assert.dom(hex).doesNotHaveAttribute("aria-invalid");
  });

  test("shows the color error in the hex prefix on both style tabs", async function (assert) {
    await visit("/new-category");
    await click(".category-style-trigger");
    const hex = ".category-style-content input[name=color]";
    const prefix = ".category-style-content .d-color-input__prefix";
    const message = i18n("category.color_validations.non_hexdecimal");

    for (const tab of ["icon", "square"]) {
      await click(`[data-d-tab='${tab}']`);
      await fillIn(hex, "AB");
      assert
        .dom(prefix)
        .hasText("#", `${tab} keeps the prefix while typing a partial color`);
      await fillIn(hex, "AB1C2D");
      await blur(hex);
      assert.dom(prefix).hasText("#", `${tab} accepts the completed color`);
      await fillIn(hex, "ABZ");
      await blur(hex);
      assert
        .dom(`${prefix} button`)
        .hasAria("label", message, `${tab} names the warning`);
      await click(`${prefix} button`);
      assert
        .dom("[role='tooltip']")
        .hasText(message, `${tab} explains the error`);
      await fillIn(hex, "ABC");
      assert
        .dom(prefix)
        .hasText("#", `${tab} restores the prefix when the color is valid`);
      assert
        .dom("[role='tooltip']")
        .doesNotExist(`${tab} dismisses the warning`);
    }
  });

  test("switching from Emoji to Square clears a submitted emoji error", async function (assert) {
    await visit("/new-category");
    await fillIn("input.category-name", "Harbor");
    await click(".category-style-trigger");
    await click("[data-d-tab='emoji']");
    await click(".category-style-trigger");
    await click("#save-category");

    const error = "#control-style_type .form-kit__errors";
    assert.dom(error).hasText(i18n("category.validations.emoji_required"));
    await click(".category-style-trigger");
    await click("[data-d-tab='square']");
    assert
      .dom(error)
      .doesNotExist("the new style is valid before another save");
    assert.dom(".category-style-trigger").doesNotHaveAttribute("aria-invalid");
  });

  test("validates a closed emoji tab and resets the combined field", async function (assert) {
    await visit("/new-category");
    await fillIn("input.category-name", "Harbor");
    await click(".category-style-trigger");
    await click("[data-d-tab='emoji']");
    await click(".category-style-trigger");
    await click(".category-show-advanced-tabs-toggle");
    await click(".edit-category-images a");
    await click("#save-category");

    assert.strictEqual(
      currentURL(),
      "/new-category/general",
      "the URL returns to General for a missing emoji"
    );
    assert
      .dom("#control-style_type .form-kit__errors")
      .hasText(
        i18n("category.validations.emoji_required"),
        "a missing emoji is reported beside the field"
      );

    await click(".category-style-trigger");
    await click(".emoji-picker__section [data-emoji='smiley_cat']");
    assert
      .dom("#control-style_type .form-kit__errors")
      .doesNotExist(
        "selecting an emoji clears the submitted error immediately"
      );
    assert
      .dom(".category-style-trigger")
      .hasAria(
        "label",
        i18n("category.choose_style_with_emoji", { name: "smiley cat" })
      );
    assert
      .dom(".category-style-trigger img.emoji")
      .hasAttribute("title", "smiley_cat");
    await click(".category-style-trigger");
    assert
      .dom(".emoji-picker [data-emoji='smiley_cat'][aria-current='true']")
      .exists("marks the selected emoji");
    await click(".category-style-trigger");

    await click(".d-floating-control-bar .btn-default");
    assert
      .dom("input.category-name")
      .hasValue("Discussion", "restores the original name");
    assert
      .dom(".category-style-trigger .d-icon-square-full")
      .exists("restores the original icon");
    assert.dom("#control-style_type .form-kit__errors").doesNotExist();
  });
});
