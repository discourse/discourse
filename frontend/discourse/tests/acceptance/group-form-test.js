import { click, currentURL, visit } from "@ember/test-helpers";
import { test } from "qunit";
import Site from "discourse/models/site";
import { parsePostData } from "discourse/tests/helpers/create-pretender";
import formKit from "discourse/tests/helpers/form-kit-helper";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";
import { i18n } from "discourse-i18n";

const FORM = ".group-form .form-kit";

acceptance("Group form - new group", function (needs) {
  let createdWith;
  let takenSlugs;

  needs.user();
  needs.settings({ enable_simplified_group_creation: true });
  needs.hooks.beforeEach(function () {
    createdWith = null;
    takenSlugs = ["taken"];
  });
  needs.pretender((server, helper) => {
    server.get("/groups/check-name", (request) => {
      const available = !takenSlugs.includes(request.queryParams.group_name);
      return helper.response({ available });
    });
    server.post("/admin/groups", (request) => {
      createdWith = parsePostData(request.requestBody).group;
      return helper.response({
        basic_group: {
          id: 99,
          automatic: false,
          name: createdWith.name,
          full_name: createdWith.full_name,
          user_count: 0,
        },
      });
    });
    server.get("/groups/design-team.json", () =>
      helper.response({
        group: { id: 99, name: "design-team", automatic: false, user_count: 0 },
        extras: { visible_group_names: ["design-team"] },
      })
    );
    server.get("/groups/design-team/members.json", () =>
      helper.response({
        members: [],
        meta: { total: 0, limit: 50, offset: 0 },
      })
    );
  });

  test("shows only the general settings by default", async function (assert) {
    await visit("/g/custom/new");

    assert.form(FORM).field("full_name").exists("the group name is shown");
    assert
      .dom(".group-form__nav-item")
      .doesNotExist("the tabs are hidden until advanced settings are on");
    assert
      .dom(".group-form__panel[data-tab='access']")
      .doesNotExist("the advanced panels are not rendered");
  });

  test("shows the tabs when advanced settings are on", async function (assert) {
    await visit("/g/custom/new");
    await click(".group-form__advanced-toggle");

    assert
      .dom(".group-form__nav-item")
      .exists({ count: 3 }, "there is a tab per settings area");
    assert
      .dom(".group-form__panel[data-tab='general']")
      .isVisible("the general tab is selected first");

    await click(".group-form__nav-item[data-tab='access'] a");

    assert
      .dom(".group-form__panel[data-tab='access']")
      .isVisible("the selected tab is shown");
    assert
      .dom(".group-form__panel[data-tab='general']")
      .isNotVisible("the other tabs are hidden");
    assert
      .dom(".group-form .form-kit__container-optional")
      .doesNotExist("no field is marked as optional");

    await click(".group-form__advanced-toggle");

    assert
      .dom(".group-form__panel[data-tab='general']")
      .isVisible("turning advanced settings off returns to general");
  });

  test("generates the slug from the group name", async function (assert) {
    await visit("/g/custom/new");
    await formKit(FORM).field("full_name").fillIn("Design team");

    assert
      .form(FORM)
      .field("name")
      .hasValue("design-team", "the slug follows the group name");
    assert
      .dom(".group-form__slug-tip.good")
      .hasText(i18n("groups.form.slug_available"), "the slug is checked");

    await formKit(FORM).field("name").fillIn("designers");
    await formKit(FORM).field("full_name").fillIn("Design crew");

    assert
      .form(FORM)
      .field("name")
      .hasValue("designers", "an edited slug is left alone");
  });

  test("generates a slug from a group name with accents", async function (assert) {
    await visit("/g/custom/new");
    await formKit(FORM).field("full_name").fillIn("Équipe créative");

    assert
      .form(FORM)
      .field("name")
      .hasValue("equipe-creative", "accented letters become plain letters");
  });

  test("shortens a generated slug to the allowed length", async function (assert) {
    this.siteSettings.max_username_length = 10;

    await visit("/g/custom/new");
    await formKit(FORM).field("full_name").fillIn("Design team leads");

    assert
      .form(FORM)
      .field("name")
      .hasValue("design-tea", "the slug is cut at the maximum length");
  });

  test("warns when the slug is not available", async function (assert) {
    await visit("/g/custom/new");
    await formKit(FORM).field("full_name").fillIn("Taken");

    assert
      .dom(".group-form__slug-tip.bad")
      .hasText(
        i18n("groups.form.slug_not_available"),
        "the tip says the slug is taken"
      );

    await click("#save-group");

    assert
      .form(FORM)
      .field("name")
      .hasError(
        i18n("groups.form.slug_not_available"),
        "the slug blocks the save"
      );
    assert.strictEqual(createdWith, null, "nothing is sent to the server");
  });

  test("checks a slug again after it was not available", async function (assert) {
    await visit("/g/custom/new");
    await formKit(FORM).field("name").fillIn("taken");

    assert.dom(".group-form__slug-tip.bad").exists("the slug is taken");

    takenSlugs = [];
    await formKit(FORM).field("name").fillIn("other");
    await formKit(FORM).field("name").fillIn("taken");

    assert
      .dom(".group-form__slug-tip.good")
      .exists("the slug is available once the other group gave it up");
  });

  test("requires a group slug", async function (assert) {
    await visit("/g/custom/new");
    await click(".group-form__advanced-toggle");
    await click(".group-form__nav-item[data-tab='member_experience'] a");
    await click("#save-group");

    assert.form(FORM).field("full_name").hasNoErrors("the name is optional");
    assert
      .form(FORM)
      .field("name")
      .hasError(i18n("form_kit.errors.required"), "the slug is required");
    assert
      .dom(".group-form__panel[data-tab='general']")
      .isVisible("the tab with the errors is shown");
    assert.strictEqual(createdWith, null, "nothing is sent to the server");
  });

  test("creates the group", async function (assert) {
    const initialGroupCount = Site.current().groups.length;

    await visit("/g/custom/new");
    await formKit(FORM).field("full_name").fillIn("Design team");
    await formKit(FORM).field("join_method").select("free");
    await formKit(FORM).field("public_exit").toggle();
    await click("#save-group");

    assert.strictEqual(createdWith.full_name, "Design team", "sends the name");
    assert.strictEqual(createdWith.name, "design-team", "sends the slug");
    assert.strictEqual(
      createdWith.public_admission,
      "true",
      "sends the join method"
    );
    assert.strictEqual(
      createdWith.allow_membership_requests,
      "false",
      "only one join method is on"
    );
    assert.strictEqual(createdWith.public_exit, "true", "sends the exit rule");
    assert.strictEqual(
      createdWith.flair_icon,
      undefined,
      "a new group has no flair"
    );
    assert.strictEqual(currentURL(), "/g/design-team", "goes to the new group");
    assert.strictEqual(
      Site.current().groups.length,
      initialGroupCount + 1,
      "the site knows about the new group"
    );
  });

  test("creates a group without a group name", async function (assert) {
    await visit("/g/custom/new");
    await formKit(FORM).field("name").fillIn("design-team");
    await click("#save-group");

    assert.strictEqual(createdWith.full_name, "", "sends no name");
    assert.strictEqual(createdWith.name, "design-team", "sends the slug");
    assert.strictEqual(currentURL(), "/g/design-team", "goes to the new group");
  });

  test("creates a group after the group name was cleared", async function (assert) {
    await visit("/g/custom/new");
    await formKit(FORM).field("name").fillIn("design-team");
    await formKit(FORM).field("full_name").fillIn("Design team");
    await formKit(FORM).field("full_name").fillIn("");
    await click("#save-group");

    assert.strictEqual(createdWith.full_name, "", "sends no name");
    assert.strictEqual(createdWith.name, "design-team", "keeps the slug");
  });

  test("has a submit button in the form, for the Enter key", async function (assert) {
    await visit("/g/custom/new");
    await formKit(FORM).field("name").fillIn("design-team");
    await click(`${FORM} button[type='submit']`);

    assert.strictEqual(createdWith.name, "design-team", "creates the group");
  });

  test("sends the advanced settings", async function (assert) {
    await visit("/g/custom/new");
    await click(".group-form__advanced-toggle");
    await formKit(FORM).field("full_name").fillIn("Design team");
    await click(".group-form__nav-item[data-tab='access'] a");
    await formKit(FORM).field("mentionable_level").select("99");
    await click(".group-form__nav-item[data-tab='member_experience'] a");
    await formKit(FORM).field("publish_read_state").toggle();
    await formKit(FORM).field("grant_trust_level").select("2");
    await click("#save-group");

    assert.strictEqual(
      createdWith.mentionable_level,
      "99",
      "sends who can mention the group"
    );
    assert.strictEqual(
      createdWith.publish_read_state,
      "true",
      "sends the read receipts setting"
    );
    assert.strictEqual(
      createdWith.grant_trust_level,
      "2",
      "sends the trust level"
    );
  });

  test("limits group visibility when users can join by themselves", async function (assert) {
    await visit("/g/custom/new");
    await click(".group-form__advanced-toggle");
    await click(".group-form__nav-item[data-tab='access'] a");
    await formKit(FORM).field("visibility_level").select("3");
    await click(".group-form__nav-item[data-tab='general'] a");
    await formKit(FORM).field("join_method").select("request");

    assert
      .form(FORM)
      .field("visibility_level")
      .hasValue("0", "a restricted group becomes visible to everyone");
    assert
      .form(FORM)
      .field("membership_request_template")
      .exists("the request template is offered");
  });

  test("shows the flair settings for the chosen flair type", async function (assert) {
    await visit("/g/custom/new");
    await click(".group-form__advanced-toggle");
    await click(".group-form__nav-item[data-tab='member_experience'] a");

    assert
      .form(FORM)
      .field("flair_bg_color")
      .doesNotExist("there are no flair settings without a flair");
    assert
      .dom(".group-form-flair__preview .avatar-flair")
      .doesNotExist("the preview has no flair");

    await click(".group-form-flair input[type='radio'][value='icon']");

    assert
      .form(FORM)
      .field("flair_icon")
      .exists("an icon flair has an icon picker");
    assert
      .form(FORM)
      .field("flair_bg_color")
      .exists("an icon flair has a background color");
    assert
      .form(FORM)
      .field("flair_color")
      .exists("an icon flair has an icon color");

    await click(".group-form-flair input[type='radio'][value='image']");

    assert
      .form(FORM)
      .field("flair_url")
      .exists("an image flair has an uploader");
    assert
      .form(FORM)
      .field("flair_color")
      .doesNotExist("an image flair has no icon color");
  });
});

acceptance("Group form - flag off", function (needs) {
  needs.user();
  needs.settings({ enable_simplified_group_creation: false });

  test("keeps the current new group page", async function (assert) {
    await visit("/g/custom/new");

    assert.dom(".group-form").doesNotExist("the new form is not shown");
    assert.dom(".groups-form").exists("the current form is shown");
  });
});
