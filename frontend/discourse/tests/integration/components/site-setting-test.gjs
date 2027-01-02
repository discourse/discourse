import { tracked } from "@glimmer/tracking";
import { getOwner } from "@ember/owner";
import {
  clearRender,
  click,
  fillIn,
  find,
  findAll,
  render,
  settled,
  triggerEvent,
  waitUntil,
} from "@ember/test-helpers";
import { module, test } from "qunit";
import sinon from "sinon";
import AdminSiteSettingsChangesBanner from "discourse/admin/components/admin-site-settings-changes-banner";
import SiteSettingComponent from "discourse/admin/components/site-setting";
import ThemeSiteSettingEditor from "discourse/admin/components/theme-site-setting-editor";
import ThemeTranslation from "discourse/admin/components/theme-translation";
import SiteSetting from "discourse/admin/models/site-setting";
import ThemeSettings from "discourse/admin/models/theme-settings";
import ThemeSiteSettings from "discourse/admin/models/theme-site-settings";
import DMenus from "discourse/float-kit/components/d-menus";
import { withPluginApi } from "discourse/lib/plugin-api";
import Site from "discourse/models/site";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, {
  parsePostData,
  response,
} from "discourse/tests/helpers/create-pretender";
import emojiPicker from "discourse/tests/helpers/emoji-picker-helper";
import {
  logIn,
  publishToMessageBus,
  updateCurrentUser,
} from "discourse/tests/helpers/qunit-helpers";
import selectKit from "discourse/tests/helpers/select-kit-helper";
import dSelect from "discourse/tests/helpers/ui-kit/select/d-select-helper";
import { i18n } from "discourse-i18n";

function captureSave(setting) {
  const body = {};

  pretender.put(`/admin/site_settings/${setting}`, (request) => {
    Object.assign(body, parsePostData(request.requestBody));
    return response(200, {});
  });

  return body;
}

function renderSetting(props) {
  const setting = SiteSetting.create(props);
  return render(
    <template><SiteSettingComponent @setting={{setting}} /></template>
  );
}

module("Integration | Component | SiteSetting", function (hooks) {
  setupRenderingTest(hooks);

  test("plain site settings have no theme anchor", async function (assert) {
    await renderSetting({
      setting: "test_setting",
      value: true,
      type: "bool",
    });

    assert.dom(".setting").doesNotHaveClass("linkable");
    assert.dom(".setting").doesNotHaveAttribute("id");
    assert.dom(".setting-link").doesNotExist();
    assert.dom(".setting-label h3").doesNotHaveAttribute("tabindex");
  });

  test("text-like settings share the string row class", async function (assert) {
    await renderSetting({
      setting: "test_ratio",
      value: "1.5",
      type: "float",
    });

    assert.dom(".row.setting").hasClass("string");
    assert.dom(".row.setting").doesNotHaveClass("float");
  });

  test("displays host-list setting value", async function (assert) {
    await renderSetting({
      setting: "blocked_onebox_domains",
      value: "a.com|b.com",
      type: "host_list",
    });

    assert.dom(".formatted-selection").hasText("a.com, b.com");
  });

  test("error response with html_message is rendered as HTML", async function (assert) {
    const message = "<h1>Unable to update site settings</h1>";

    pretender.put("/admin/site_settings/test_setting", () => {
      return response(422, { html_message: true, errors: [message] });
    });

    await renderSetting({
      setting: "test_setting",
      value: "",
      type: "string",
    });
    await fillIn(".setting input", "value");
    await click(".setting .d-icon-check");

    assert.dom(".validation-error").includesHtml(message);
  });

  test("error response without html_message is not rendered as HTML", async function (assert) {
    const message = "<h1>Unable to update site settings</h1>";

    pretender.put("/admin/site_settings/test_setting", () => {
      return response(422, { errors: [message] });
    });

    await renderSetting({
      setting: "test_setting",
      value: "",
      type: "string",
    });
    await fillIn(".setting input", "value");
    await click(".setting .d-icon-check");

    assert.dom(".validation-error h1").doesNotExist();
  });

  test("error response with html_message discards changes", async function (assert) {
    pretender.put("/admin/site_settings/test_setting", () => {
      return response(422, {
        html_message: true,
        errors: ["<a href='/somewhere'>Fix this</a>"],
      });
    });

    await renderSetting({
      setting: "test_setting",
      value: "original",
      type: "string",
    });
    await fillIn(".setting input", "new value");
    await click(".setting .d-icon-check");

    assert.dom(".setting input").hasValue("original");
  });

  test("displays file types list setting", async function (assert) {
    await renderSetting({
      setting: "theme_authorized_extensions",
      value: "jpg|jpeg|png",
      type: "file_types_list",
    });

    assert
      .dom(".form-kit__field .formatted-selection")
      .hasText("jpg, jpeg, png");

    await click(".file-types-list__button.image");

    assert
      .dom(".formatted-selection")
      .hasText("jpg, jpeg, png, gif, heic, heif, webp, avif, svg");
    assert
      .dom(".file-types-list__button.image")
      .isDisabled("nothing is left to add once every image type is allowed");
  });

  test("prevents decimal in integer setting input", async function (assert) {
    await renderSetting({
      setting: "suggested_topics_unread_max_days_old",
      value: "",
      type: "integer",
    });

    const input = document.querySelector("input[type='number']");
    const isPrevented = (key) => {
      const event = new KeyboardEvent("keydown", {
        key,
        bubbles: true,
        cancelable: true,
      });
      input.dispatchEvent(event);
      return event.defaultPrevented;
    };

    assert.true(isPrevented(","), "prevents ,");
    assert.true(isPrevented("."), "prevents .");
    assert.false(isPrevented("9"), "allows 9");
  });

  test("does not consider an integer setting overridden if the value is the same as the default", async function (assert) {
    await renderSetting({
      setting: "suggested_topics_unread_max_days_old",
      value: "99",
      default: "99",
      type: "integer",
    });
    await fillIn("input[type='number']", "90");
    assert.dom("input[type='number']").hasValue("90");
    await fillIn("input[type='number']", "99");
    assert
      .dom("[data-setting='suggested_topics_unread_max_days_old']")
      .hasNoClass("overridden");
  });

  test("integer setting renders its description below the control", async function (assert) {
    await renderSetting({
      setting: "test_int",
      value: "5",
      type: "integer",
      description: "Some helpful text",
    });
    assert.dom(".setting-value .desc").hasText("Some helpful text");
    assert
      .dom(".form-kit__container-description")
      .doesNotExist("the FormKit field does not render its own description");
  });

  test("submitting an unchanged setting does not trigger a save request", async function (assert) {
    let requested = false;
    pretender.put("/admin/site_settings/test_int", () => {
      requested = true;
      return response(200, {});
    });
    pretender.put("/admin/site_settings/bulk_update.json", () => {
      requested = true;
      return response(200, {});
    });

    await renderSetting({
      setting: "test_int",
      value: "5",
      default: "5",
      type: "integer",
    });
    await triggerEvent("form", "submit");

    assert.false(requested);
  });

  test("typing in an integer setting does not remount the input", async function (assert) {
    await renderSetting({
      setting: "test_int",
      value: "5",
      default: "5",
      type: "integer",
    });

    const input = document.querySelector("input[type='number']");
    await fillIn(input, "42");

    assert.strictEqual(document.querySelector("input[type='number']"), input);
    assert.dom(".setting-controls .btn-success").exists();
  });

  test("clearing an integer setting does not mark it dirty", async function (assert) {
    await renderSetting({
      setting: "test_int",
      value: "5",
      default: "5",
      type: "integer",
    });
    await fillIn("input[type='number']", "");

    assert.dom(".setting-controls .btn-success").doesNotExist();
  });

  test("cancelling a changed integer setting reverts the input", async function (assert) {
    await renderSetting({
      setting: "test_int",
      value: "90",
      default: "90",
      type: "integer",
    });
    await fillIn("input[type='number']", "50");
    assert.dom("input[type='number']").hasValue("50");
    await click(".setting-controls .btn-danger");
    assert.dom("input[type='number']").hasValue("90");
  });

  test("resetting an overridden integer setting reverts the input", async function (assert) {
    await renderSetting({
      setting: "test_int",
      value: "50",
      default: "90",
      type: "integer",
    });
    assert.dom("input[type='number']").hasValue("50");
    await click(".setting-controls__undo");
    assert.dom("input[type='number']").hasValue("90");
  });

  test("toggling a bool setting on and saving persists the wire value", async function (assert) {
    const body = captureSave("test_bool");

    await renderSetting({
      setting: "test_bool",
      value: "false",
      default: "false",
      type: "bool",
    });
    await click("input[type='checkbox']");
    await click(".setting-controls .btn-success");

    assert.strictEqual(body.test_bool, "true");
  });

  test("rewrites setting links in a bool setting description", async function (assert) {
    logIn(getOwner(this));
    updateCurrentUser({ admin: true });

    await renderSetting({
      setting: "test_bool",
      value: "false",
      type: "bool",
      description:
        '<a class="site-setting-link" href="/admin/site_settings/category/all_results?filter=title" data-setting-name="title" data-setting-area="about">Title</a>',
    });

    assert
      .dom("a.site-setting-link")
      .hasAttribute("href", "/admin/all-settings?filter=title");
  });

  test("Input for secret site setting is hidden by default", async function (assert) {
    await renderSetting({
      setting: "test_setting",
      secret: true,
      value: "foo",
    });

    assert.dom(".form-kit__control-password").hasAttribute("type", "password");
    assert
      .dom(".form-kit__control-password")
      .hasAttribute(
        "autocomplete",
        "new-password",
        "does not let password managers autofill credentials"
      );
    await click(".form-kit__control-password-toggle");
    assert.dom(".form-kit__control-password").hasAttribute("type", "text");
  });

  test("an enum setting renders its preview and keeps it in sync", async function (assert) {
    await renderSetting({
      setting: "tag_style",
      value: "simple",
      type: "enum",
      preview: '<span class="tag-preview">{{value}}</span>',
      valid_values: [
        { name: "Simple", value: "simple" },
        { name: "Box", value: "box" },
      ],
    });

    assert.dom(".preview .tag-preview").hasText("simple");

    await fillIn(".form-kit__control-select", "box");

    assert.dom(".preview .tag-preview").hasText("box");
  });

  test("a category setting selects the stored category", async function (assert) {
    const category = Site.current().categories[0];

    await renderSetting({
      setting: "shared_drafts_category",
      value: String(category.id),
      default: "",
      type: "category",
    });

    assert
      .dom(".category-chooser .selected-name")
      .hasAttribute(
        "data-name",
        category.name,
        "the header names the stored category instead of its id"
      );

    await selectKit(".category-chooser").expand();

    assert
      .dom(`.category-row[data-value="${category.id}"]`)
      .hasClass("is-selected", "the stored category is highlighted");
  });

  test("a category setting can be cleared from the dropdown", async function (assert) {
    const body = captureSave("default_composer_category");

    await renderSetting({
      setting: "default_composer_category",
      value: String(Site.current().categories[0].id),
      default: "",
      type: "category",
    });

    const chooser = selectKit(".category-chooser");
    await chooser.expand();
    await chooser.selectRowByName(i18n("admin.site_settings.no_category"));
    await click(".setting-controls__ok");

    assert.strictEqual(
      body.default_composer_category,
      "",
      "choosing no category saves an empty value"
    );
  });

  test("an unset category setting shows no category", async function (assert) {
    await renderSetting({
      setting: "shared_drafts_category",
      value: "",
      default: "",
      type: "category",
    });

    assert
      .dom(".category-chooser .selected-name")
      .hasText(
        i18n("admin.site_settings.no_category"),
        "the empty header uses the no category label"
      );
  });

  test("a category setting can be cleared with the new select controls", async function (assert) {
    this.siteSettings.enable_new_select_controls = true;
    const body = captureSave("default_composer_category");

    await renderSetting({
      setting: "default_composer_category",
      value: String(Site.current().categories[0].id),
      default: "",
      type: "category",
    });

    const select = ".form-kit__field .d-select";
    assert.dSelect(select).hasClear();
    await dSelect(select).open();
    assert
      .dSelect(select)
      .hasNoNoneOption("no category isn't a choice, just an empty setting");

    await dSelect(select).clear();
    assert
      .dSelect(select)
      .hasPlaceholder(
        i18n("admin.site_settings.no_category"),
        "the empty field says no category"
      )
      .hasNoClear("there is nothing left to clear");
    await click(".setting-controls__ok");

    assert.strictEqual(
      body.default_composer_category,
      "",
      "clearing saves an empty value"
    );
  });

  test("a disabled tag list setting cannot be edited", async function (assert) {
    await renderSetting({
      setting: "digest_suppress_tags",
      value: "dog",
      default: "",
      type: "tag_list",
      disabled: true,
    });

    assert.dom(".tag-chooser").hasClass("is-disabled");
  });

  for (const [type, saved] of [
    ["list", "a|b"],
    ["value_list", "a\nb"],
    ["url_list", "a\nb"],
  ]) {
    test(`a ${type} setting saves the added value in its wire format`, async function (assert) {
      const body = captureSave("test_values");

      await renderSetting({ setting: "test_values", value: "a", type });

      const adder = selectKit(".form-kit__field .value-list .select-kit");
      await adder.expand();
      await adder.fillInFilter("b");
      await adder.keyboard("Enter");
      await click(".setting-controls__ok");

      assert.strictEqual(body.test_values, saved);
    });
  }

  test("a simple list setting saves the typed values as a pipe-delimited value", async function (assert) {
    const body = captureSave("test_simple");

    await renderSetting({
      setting: "test_simple",
      value: "a",
      type: "list",
      list_type: "simple",
    });

    await fillIn(".form-kit__field .add-value-input", "b");
    await click(".form-kit__field .add-value-btn");
    await click(".setting-controls__ok");

    assert.strictEqual(body.test_simple, "a|b");
  });

  test("an emoji list setting saves the remaining emojis as a pipe-delimited value", async function (assert) {
    const body = captureSave("test_emojis");

    await renderSetting({
      setting: "test_emojis",
      value: "smile|heart",
      type: "list",
      list_type: "emoji",
    });

    await click(
      ".form-kit__field .emoji-value-list .value[data-index='0'] .remove-value-btn"
    );
    await click(".setting-controls__ok");

    assert.strictEqual(body.test_emojis, "heart");
  });

  // parity: settings.emoji-list.replace
  test("clicking an emoji in a list setting swaps it for another", async function (assert) {
    const body = captureSave("test_emojis");
    const setting = SiteSetting.create({
      setting: "test_emojis",
      value: "smile|heart",
      type: "list",
      list_type: "emoji",
    });

    await render(
      <template>
        <SiteSettingComponent @setting={{setting}} />
        <DMenus />
      </template>
    );
    await click(".emoji-value-list .value[data-index='1'] .emoji-details");
    await emojiPicker().select("grinning");
    await click(".setting-controls__ok");

    assert.strictEqual(body.test_emojis, "smile|grinning");
  });

  test("a secret list setting saves key and secret pairs", async function (assert) {
    const body = captureSave("test_secrets");

    await renderSetting({
      setting: "test_secrets",
      value: "k1|s1",
      type: "list",
      list_type: "secret",
    });

    await fillIn(".form-kit__field .new-value-input.key", "k2");
    await fillIn(".form-kit__field .new-value-input.secret", "s2");
    await click(".form-kit__field .add-value-btn");
    await click(".setting-controls__ok");

    assert.strictEqual(body.test_secrets, "k1|s1\nk2|s2");
  });

  test("a secret list setting masks its secrets and reports invalid input", async function (assert) {
    await renderSetting({
      setting: "test_secrets",
      value: "k1|s1",
      type: "list",
      list_type: "secret",
      secret: true,
    });

    assert.dom(".form-kit__control-password").doesNotExist();
    assert
      .dom(".value[data-index='0'] .secret")
      .hasAttribute("type", "password");
    assert.dom(".new-value-input.secret").hasAttribute("type", "password");

    await click(".form-kit__field .add-value-btn");

    assert
      .dom(".form-kit__field .form-kit__errors")
      .hasText(i18n("admin.site_settings.secret_list.invalid_input"));

    await fillIn(".form-kit__field .new-value-input.key", "k1");
    await fillIn(".form-kit__field .new-value-input.secret", "s2");
    await click(".form-kit__field .add-value-btn");

    assert
      .dom(".form-kit__field .form-kit__errors")
      .hasText(
        i18n("admin.site_settings.secret_list.already_exists", { key: "k1" }),
        "a new rejection replaces the previous message"
      );
  });

  test("a secret list setting shows its key and value placeholders", async function (assert) {
    await renderSetting({
      setting: "test_secrets",
      value: "",
      type: "list",
      list_type: "secret",
      placeholder: { key: "www.example.com", value: "a secret" },
    });

    assert
      .dom(".form-kit__field .new-value-input.key")
      .hasAttribute("placeholder", "www.example.com");
    assert
      .dom(".form-kit__field .new-value-input.secret")
      .hasAttribute("placeholder", "a secret");
  });

  test("a file types list setting adds default types to an empty value", async function (assert) {
    const body = captureSave("test_types");

    await renderSetting({
      setting: "test_types",
      value: "",
      type: "file_types_list",
    });

    assert
      .dom(".form-kit__control-custom > .file-types-list__button")
      .doesNotExist("the buttons are not stretched as direct control children");
    assert.dom(".file-types-list > .file-types-list__button").exists();

    await click(".form-kit__field .file-types-list__button.video");
    await click(".setting-controls__ok");

    assert.strictEqual(body.test_types, "mov|mp4|webm|m4v|3gp|ogv|avi|mpeg");
  });

  test("a file types list setting picks its types with the new select controls", async function (assert) {
    this.siteSettings.enable_new_select_controls = true;
    let body;
    pretender.put("/admin/site_settings/test_types", (request) => {
      body = parsePostData(request.requestBody);
      return response(200, {});
    });

    await renderSetting({
      setting: "test_types",
      value: "jpg|png",
      type: "file_types_list",
    });

    const control = ".form-kit__field .file-types-list .d-select";
    assert.dSelect(control).hasName("jpg,png");
    assert
      .dom(dSelect(control).combobox())
      .hasAria("label", "test_types", "the picker is named after the setting");

    assert
      .dom(".file-types-list > .file-types-list__button")
      .doesNotExist("the add-types buttons aren't drawn under the field");

    await dSelect(control).selectCreate("mp3");

    const buttons = dSelect(control).footerElement();
    const labelId = buttons
      .querySelector(".file-types-list__buttons")
      ?.getAttribute("aria-labelledby");
    assert
      .dom(".file-types-list__buttons", buttons)
      .hasAttribute("role", "group", "the add-types buttons form a group");
    assert
      .dom(labelId ? `#${labelId}` : ".no-label")
      .hasText(
        i18n("admin.site_settings.file_types_list.add_common_types"),
        "named by the label drawn before them"
      );

    await click(
      dSelect(control)
        .footerElement()
        .querySelector(".file-types-list__button.document")
    );
    assert
      .dSelect(control)
      .hasName(
        "jpg,png,mp3,txt,pdf,doc,docx,csv",
        "a typed type and the default document types join the list"
      );

    await click(".setting-controls__ok");
    assert.strictEqual(body.test_types, "jpg|png|mp3|txt|pdf|doc|docx|csv");
  });

  test("a file types list setting only offers the default types it would add", async function (assert) {
    await renderSetting({
      setting: "test_types",
      value: "gif|png|jpeg|jpg|heic|heif|webp|avif|svg|mp4",
      type: "file_types_list",
    });

    const images = ".form-kit__field .file-types-list__button.image";
    const videos = ".form-kit__field .file-types-list__button.video";

    assert
      .dom(images)
      .isDisabled("every image type is allowed already")
      .hasAttribute(
        "title",
        i18n("admin.site_settings.file_types_list.already_allowed", {
          types: "gif, png, jpeg, jpg, heic, heif, webp, avif, svg",
        }),
        "and the title says so"
      );
    assert
      .dom(videos)
      .isEnabled("some video types are missing")
      .hasAttribute(
        "title",
        i18n("admin.site_settings.file_types_list.add_types_title", {
          types: "mov, webm, m4v, 3gp, ogv, avi, mpeg",
        }),
        "and the title lists only those"
      );

    const list = selectKit(".form-kit__field .file-types-list .select-kit");
    await list.expand();
    await list.deselectItemByValue("png");

    assert
      .dom(images)
      .isEnabled("removing an image type offers it again")
      .hasAttribute(
        "title",
        i18n("admin.site_settings.file_types_list.add_types_title", {
          types: "png",
        })
      );
  });

  test("a file types list setting only offers the default types it would add with the new select controls", async function (assert) {
    this.siteSettings.enable_new_select_controls = true;

    await renderSetting({
      setting: "test_types",
      value: "gif|png|jpeg|jpg|heic|heif|webp|avif|svg|mp4",
      type: "file_types_list",
    });

    const control = ".form-kit__field .file-types-list .d-select";
    await dSelect(control).open();
    // The footer draws its buttons again after each change, so look them up each time.
    const button = (type) =>
      dSelect(control)
        .footerElement()
        .querySelector(`.file-types-list__button.${type}`);

    assert
      .dom(button("image"))
      .isDisabled("every image type is allowed already")
      .hasAttribute(
        "title",
        i18n("admin.site_settings.file_types_list.already_allowed", {
          types: "gif, png, jpeg, jpg, heic, heif, webp, avif, svg",
        }),
        "and the title says so"
      );
    assert
      .dom(button("video"))
      .isEnabled("some video types are missing")
      .hasAttribute(
        "title",
        i18n("admin.site_settings.file_types_list.add_types_title", {
          types: "mov, webm, m4v, 3gp, ogv, avi, mpeg",
        }),
        "and the title lists only those"
      );

    await dSelect(control).select("png");

    assert
      .dom(button("image"))
      .isEnabled("removing an image type offers it again")
      .hasAttribute(
        "title",
        i18n("admin.site_settings.file_types_list.add_types_title", {
          types: "png",
        })
      );
  });

  test("a disabled file types list setting disables its add-types buttons", async function (assert) {
    await renderSetting({
      setting: "test_types",
      value: "jpg",
      type: "file_types_list",
      disabled: true,
    });

    assert
      .dom(".form-kit__field .file-types-list__button.video")
      .isDisabled("even when it would add types");
  });

  test("a disabled file types list setting can't be changed with the new select controls", async function (assert) {
    this.siteSettings.enable_new_select_controls = true;

    await renderSetting({
      setting: "test_types",
      value: "jpg",
      type: "file_types_list",
      disabled: true,
    });

    assert
      .dSelect(".form-kit__field .file-types-list .d-select")
      .isDisabled("the picker follows the setting");
    assert
      .dom(".file-types-list__button")
      .doesNotExist(
        "the add-types buttons stay in the panel, which can't open"
      );
  });

  test("an enum setting whose default is blank can be cleared with the new select controls", async function (assert) {
    this.siteSettings.enable_new_select_controls = true;
    let body;
    pretender.put("/admin/site_settings/onebox_locale", (request) => {
      body = parsePostData(request.requestBody);
      return response(200, {});
    });

    await renderSetting({
      setting: "onebox_locale",
      type: "enum",
      value: "fr",
      default: "",
      valid_values: [
        { name: "English", value: "en" },
        { name: "French", value: "fr" },
      ],
    });

    await dSelect(".form-kit__field .d-select").clear();
    await click(".setting-controls__ok");
    assert.strictEqual(body.onebox_locale, "", "saves the blank default");
  });

  test("an upload setting shows its restrictions and saves a removed file", async function (assert) {
    const body = captureSave("test_upload");

    await renderSetting({
      setting: "test_upload",
      value: "/uploads/default/original/1X/notes.txt",
      type: "upload",
      authorized_extensions: "txt",
      max_file_size_kb: 512,
      upload: { original_filename: "notes.txt", human_filesize: "4 KB" },
    });

    assert.dom(".form-kit__field .file-name").hasText("notes.txt");
    assert.dom(".form-kit__field .file-size").hasText("4 KB");
    assert
      .dom(".form-kit__field .file-uploader__restrictions")
      .includesText(".txt")
      .includesText("512 KB");

    await click(".form-kit__field .file-uploader .btn-danger");
    await click(".setting-controls__ok");

    assert.strictEqual(body.test_upload, "");
  });

  // parity: settings.pbc.uploaded-image-list-row
  test("an uploaded image list setting saves the images kept in its modal", async function (assert) {
    const body = captureSave("selectable_avatars");
    const modal = getOwner(this).lookup("service:modal");
    const show = sinon.stub(modal, "show");

    await renderSetting({
      setting: "selectable_avatars",
      value: "/a.png|/b.png",
      type: "uploaded_image_list",
    });

    await click(".form-kit__field button");

    const { model } = show.firstCall.args[1];

    assert.strictEqual(model.value, "/a.png|/b.png");

    model.changeValue("/b.png");
    await settled();
    await click(".setting-controls__ok");

    assert.strictEqual(body.selectable_avatars, "/b.png");
  });

  test("a color setting saves the typed hex with its prefix", async function (assert) {
    const body = captureSave("test_color");

    await renderSetting({
      setting: "test_color",
      value: "#006699",
      type: "color",
    });

    assert.dom(".form-kit__control-color-input-hex").hasValue("006699");

    await fillIn(".form-kit__control-color-input-hex", "ff0000");
    await click(".setting-controls__ok");

    assert.strictEqual(body.test_color, "#ff0000");

    await fillIn(".form-kit__control-color-input-hex", "red");
    await click(".setting-controls__ok");

    assert.strictEqual(
      body.test_color,
      "red",
      "named colors are kept as typed"
    );
  });

  test("a color list setting saves its colors in order", async function (assert) {
    let body;
    pretender.put("/admin/site_settings/test_colors", (request) => {
      body = parsePostData(request.requestBody);
      return response(200, {});
    });

    await renderSetting({
      setting: "test_colors",
      value: "FF0000|00FF00",
      default: "",
      type: "list",
      list_type: "color",
    });

    await fillIn(".color-list__add .d-color-input__hex", "0000ff");
    await click(".color-list__add-btn");
    await click(".setting-controls__ok");

    assert.strictEqual(
      body.test_colors,
      "ff0000|00ff00|0000ff",
      "saved in lowercase"
    );
  });

  test("reorders, removes, and restores registered mobile footer tabs", async function (assert) {
    const settingName = "mobile_footer_navigation_tabs";
    const body = captureSave(settingName);
    this.siteSettings.enable_new_reordering_controls = false;

    withPluginApi((api) => {
      api.registerMobileFooterTab({
        key: "example",
        label: "mobile_tab_bar.label",
      });
    });

    await renderSetting({
      setting: settingName,
      value: "*",
      default: "*",
      type: "list",
      list_type: "mobile_footer_tabs",
    });

    assert
      .dom(".simple-list .value:first-child .value-input")
      .hasText(i18n("mobile_tab_bar.topics"), "starts with the built-in tab");
    assert
      .dom(".simple-list .value:nth-child(2) .value-input")
      .hasText(
        i18n("mobile_tab_bar.label"),
        "includes tabs the admin cannot personally access"
      );

    await click(".simple-list .value:nth-child(2) .shift-up-value-btn");
    await click(".setting-controls__ok");
    assert.true(
      body[settingName].startsWith("example|main"),
      "saves panel keys in order"
    );

    await click(".simple-list .value:first-child .remove-value-btn");
    await click(".setting-controls__ok");
    assert.false(
      body[settingName].split("|").includes("example"),
      "removes the tab from the saved list"
    );

    const tabs = selectKit(".simple-list .add-value-input");
    await tabs.expand();

    assert.strictEqual(
      tabs.rowByValue("example").name(),
      i18n("mobile_tab_bar.label"),
      "offers the removed tab by name"
    );
    await tabs.selectRowByValue("example");
    await click(".setting-controls__ok");

    assert.true(
      body[settingName].endsWith("|example"),
      "adds the tab back at the end"
    );
  });

  test("selecting specific interface languages replaces all languages", async function (assert) {
    this.siteSettings.default_locale = "en";
    let body;
    pretender.put("/admin/site_settings/allowed_user_locales", (request) => {
      body = parsePostData(request.requestBody);
      return response(200, {});
    });
    this.siteSettings.available_locales = [
      { value: "en", name: "English" },
      { value: "fr", name: "Français" },
    ];

    await renderSetting({
      setting: "allowed_user_locales",
      value: "all",
      type: "list",
      list_type: "locale",
      valid_values: [
        { value: "all", name: "allowed_user_locales.all" },
        { value: "fr", name: "languages.fr.name" },
      ],
      translate_names: true,
    });

    const locales = selectKit(".form-kit__field .list-setting");
    assert.strictEqual(
      locales.header().label(),
      i18n("allowed_user_locales.all")
    );
    await locales.expand();
    await locales.selectRowByValue("fr");
    await click(".setting-controls__ok");

    assert.strictEqual(body.allowed_user_locales, "fr");

    await locales.expand();
    await locales.selectRowByValue("all");
    await click(".setting-controls__ok");

    assert.strictEqual(body.allowed_user_locales, "all");
  });

  test("a locale list setting names its choices from the available locales", async function (assert) {
    const body = captureSave("test_locales");
    this.siteSettings.available_locales = [
      { value: "en", name: "English" },
      { value: "fr", name: "Français" },
    ];

    await renderSetting({
      setting: "test_locales",
      value: "en",
      type: "list",
      list_type: "locale",
      valid_values: [
        { value: "en", name: "en" },
        { value: "fr", name: "fr" },
      ],
    });

    const locales = selectKit(".form-kit__field .list-setting");
    await locales.expand();

    assert.strictEqual(locales.rowByValue("fr").name(), "Français");

    await locales.selectRowByValue("fr");
    await click(".setting-controls__ok");

    assert.strictEqual(body.test_locales, "en|fr");
  });

  test("a topic setting shows the saved topic", async function (assert) {
    await renderSetting({
      setting: "test_topic",
      value: "280",
      type: "topic",
    });

    assert
      .dom(".form-kit__field .topic-chooser .select-kit-header")
      .includesText("Internationalization / localization");
  });

  test("a topic setting saves the picked topic id", async function (assert) {
    const body = captureSave("test_topic");
    pretender.get("/search/query", () =>
      response({
        topics: [{ id: 42, title: "Moderator guide" }],
        posts: [{ id: 1, topic_id: 42 }],
      })
    );

    await renderSetting({
      setting: "test_topic",
      value: "",
      type: "topic",
    });

    const topics = selectKit(".form-kit__field .topic-chooser");
    await topics.expand();
    await topics.fillInFilter("guide");
    await topics.selectRowByValue(42);
    await click(".setting-controls__ok");

    assert.strictEqual(body.test_topic, "42");
  });

  const savedTime = "2026-01-15T10:00:00Z";
  const pickedLocalTime = "2026-02-01T08:30";

  for (const [type, selector, saved, shown, picked, pickedWire] of [
    [
      "date",
      "input[type='date']",
      "2026-01-15",
      "2026-01-15",
      "2026-02-01",
      "2026-02-01",
    ],
    [
      "datetime",
      "input[type='datetime-local']",
      savedTime,
      moment(savedTime).local().format(moment.HTML5_FMT.DATETIME_LOCAL),
      pickedLocalTime,
      moment(pickedLocalTime).utc().format(),
    ],
  ]) {
    test(`a ${type} setting can be emptied, reset to its default and set again`, async function (assert) {
      const body = captureSave("test_when");
      const input = `.form-kit__field ${selector}`;

      await renderSetting({
        setting: "test_when",
        value: saved,
        default: saved,
        type,
      });

      await fillIn(input, "");
      await click(".setting-controls__ok");

      assert.strictEqual(body.test_when, "", "saves the emptied value");
      assert.dom(input).hasValue("");

      await click(".setting-controls__undo");

      assert.dom(input).hasValue(shown, "reset restores the default");

      await click(".setting-controls__ok");

      assert.strictEqual(body.test_when, saved);

      await fillIn(input, picked);
      await click(".setting-controls__ok");

      assert.strictEqual(body.test_when, pickedWire, "saves in wire format");
    });
  }

  test("a secret setting that is also a textarea stays readable", async function (assert) {
    await renderSetting({
      setting: "test_setting",
      secret: true,
      textarea: true,
      value: "-----BEGIN PRIVATE KEY-----",
    });

    assert.dom(".form-kit__control-textarea").exists();
    assert.dom(".form-kit__control-password").doesNotExist();
  });

  test("shows link to the staff action logs for the setting on hover", async function (assert) {
    await renderSetting({
      setting: "enable_badges",
      value: "false",
      default: "true",
      type: "bool",
    });

    await triggerEvent("[data-setting='enable_badges']", "mouseenter");

    assert
      .dom("[data-setting='enable_badges'] .staff-action-log-link")
      .exists()
      .hasAttribute(
        "href",
        `/admin/logs/staff_action_logs?filters=${encodeURIComponent(JSON.stringify({ subject: "enable_badges", action_name: "change_site_setting" }))}&force_refresh=true`
      );
  });

  // parity: settings.form-kit-rows.row
  test("horizontal rows render the setting as a FormKit row saved on its own", async function (assert) {
    const setting = SiteSetting.create({
      setting: "test_int",
      value: "5",
      default: "5",
      type: "integer",
      humanized_name: "Test int",
      description: "A number",
    });
    const body = captureSave("test_int");

    await render(
      <template>
        <SiteSettingComponent @formKitRows={{true}} @setting={{setting}} />
      </template>
    );

    assert.dom("[data-setting='test_int'] form.form-kit").exists();
    assert.dom(".setting-label h3").doesNotExist();
    assert.dom(".form-kit__container-title").hasText("Test int");
    assert.dom(".setting-controls").doesNotExist("no controls while clean");

    await fillIn("input[type='number']", "7");
    assert.dom(".setting-controls__ok").exists();

    await click(".setting-controls__ok");
    assert.deepEqual(body, { test_int: "7" });
    assert.dom(".setting-controls__ok").doesNotExist("saved");
    assert.dom(".setting-controls__undo").exists("reset to default offered");
  });

  test("horizontal rows give an enum the wide control, so long option names fit", async function (assert) {
    const setting = SiteSetting.create({
      setting: "test_enum",
      value: "a",
      default: "a",
      type: "enum",
      humanized_name: "Test enum",
      valid_values: [{ name: "A long option name", value: "a" }],
    });

    await render(
      <template>
        <SiteSettingComponent @formKitRows={{true}} @setting={{setting}} />
      </template>
    );

    assert.dom(".form-kit__field").hasClass("--max");
  });

  test("horizontal rows put notices after the description, not beside the control", async function (assert) {
    const setting = SiteSetting.create({
      setting: "test_int",
      value: "5",
      default: "5",
      type: "integer",
      depends_on: ["parent_setting"],
      depends_on_humanized_names: ["Parent setting"],
    });

    await render(
      <template>
        <SiteSettingComponent @formKitRows={{true}} @setting={{setting}} />
      </template>
    );

    assert
      .dom(".form-kit > .setting__after-description .setting-depends-on-notice")
      .exists();
    assert
      .dom(".form-kit__container-content .setting-depends-on-notice")
      .doesNotExist();
  });

  test("a row saved on its own lets the switches that needed it turn on", async function (assert) {
    const toggles = this.owner.lookup("service:admin-feature-toggles");
    toggles.values = { enable_google_oauth2_logins: false };
    toggles.needsSetupReasons = { enable_google_oauth2_logins: "No ID." };
    pretender.get("/admin/features/setup.json", () =>
      response({ needs_setup: {} })
    );
    captureSave("google_oauth2_client_id");
    await renderSetting({
      setting: "google_oauth2_client_id",
      value: "",
      type: "string",
    });

    await fillIn(".setting-value input", "id");
    await triggerEvent(".setting-value form", "submit");

    assert.strictEqual(
      toggles.needsSetup("enable_google_oauth2_logins"),
      undefined
    );
  });

  // parity: settings.form-kit-rows.cancel
  test("horizontal rows restore the saved value on cancel", async function (assert) {
    const setting = SiteSetting.create({
      setting: "test_int",
      value: "5",
      default: "5",
      type: "integer",
    });

    await render(
      <template>
        <SiteSettingComponent @formKitRows={{true}} @setting={{setting}} />
      </template>
    );

    await fillIn("input[type='number']", "9");
    await click(".setting-controls__cancel");

    assert.dom("input[type='number']").hasValue("5");
    assert.dom(".setting-controls").doesNotExist();
  });

  // parity: settings.form-kit-rows.legacy-fallback
  test("horizontal rows fall back to the classic row for settings edited in a modal", async function (assert) {
    const setting = SiteSetting.create({
      setting: "test_json",
      value: "[]",
      default: "[]",
      type: "string",
      json_schema: { type: "array" },
    });

    await render(
      <template>
        <SiteSettingComponent @formKitRows={{true}} @setting={{setting}} />
      </template>
    );

    assert.dom("[data-setting='test_json'] form.form-kit").doesNotExist();
    assert.dom("[data-setting='test_json'] .setting-label h3").exists();
    assert
      .dom("[data-setting='test_json'] .setting-value-edit-button")
      .exists();
  });

  // parity: settings.json-schema.edit
  test("a setting edited in a modal waits to be saved", async function (assert) {
    const saved = captureSave("test_json");
    await renderSetting({
      setting: "test_json",
      value: "[]",
      default: "[]",
      type: "string",
      json_schema: { type: "array", items: { type: "string" } },
    });
    await click(".setting-value-edit-button");
    const { model } = getOwner(this).lookup("service:modal").activeModal.opts;
    assert.strictEqual(model.value, "[]");
    model.updateValue('["one"]');
    await settled();

    assert.deepEqual(saved, {}, "nothing is saved yet");
    await click(".setting-controls__ok");
    assert.strictEqual(saved.test_json, '["one"]');
  });

  // parity: settings.save.failed
  test("a save that fails without a reason shows an error", async function (assert) {
    sinon.stub(console, "error");
    pretender.put("/admin/site_settings/test_setting", () => response(500, ""));
    await renderSetting({
      setting: "test_setting",
      value: "old",
      type: "string",
    });
    await fillIn(".setting input", "new");
    await click(".setting-controls__ok");

    assert.dom(".validation-error").includesText(i18n("generic_error"));
    assert.dom(".setting input").hasValue("new");
  });

  // parity: settings.form-kit-rows.history
  test("horizontal rows show history after the first successful save and after saving a reset", async function (assert) {
    const setting = SiteSetting.create({
      setting: "test_int",
      value: "5",
      default: "5",
      type: "integer",
      has_history: false,
    });
    let rejectSave = true;
    pretender.put("/admin/site_settings/test_int", () =>
      rejectSave
        ? response(422, { errors: ["Invalid value"] })
        : response(200, {})
    );

    await render(
      <template>
        <SiteSettingComponent @formKitRows={{true}} @setting={{setting}} />
      </template>
    );

    const historyLink = ".form-kit__actions .staff-action-log-link";
    assert.dom(historyLink).doesNotExist("a new setting has no history link");

    await fillIn("input[type='number']", "10");
    await click(".setting-controls__ok");
    assert.dom(".validation-error").hasText("Invalid value", "the save failed");
    await click(".setting-controls__cancel");
    assert.dom(historyLink).doesNotExist("a failed save adds no history");

    rejectSave = false;
    await fillIn("input[type='number']", "15");
    await click(".setting-controls__ok");
    assert.dom(historyLink).exists("the first successful save reveals history");

    await click(".setting-controls__undo");
    await click(".setting-controls__ok");
    assert
      .dom("input[type='number']")
      .hasValue("5", "the default was restored");
    assert.dom(".setting-controls").doesNotExist("the reset has been saved");
    assert.dom(historyLink).exists("the history link remains at the default");
  });

  test("Shows update status for default_categories_* site settings", async function (assert) {
    await renderSetting({
      setting: "default_categories_test",
      value: "",
      type: "category_list",
    });

    await publishToMessageBus("/site_setting/default_categories_test/process", {
      status: "enqueued",
    });

    assert.dom(".desc.site-setting").hasTextContaining("Update in progress");

    await publishToMessageBus("/site_setting/default_categories_test/process", {
      status: "enqueued",
      progress: "10/100",
    });

    assert.dom(".desc.site-setting").hasTextContaining("Update in progress");
    assert.dom(".desc.site-setting").hasTextContaining("10/100");

    await publishToMessageBus("/site_setting/default_categories_test/process", {
      status: "completed",
    });
    assert.dom(".desc.site-setting").hasTextContaining("Update completed");
  });

  test("Shows update status for default_tags_* site settings", async function (assert) {
    await renderSetting({
      setting: "default_tags_test",
      value: "",
      type: "tag_list",
    });

    await publishToMessageBus("/site_setting/default_tags_test/process", {
      status: "enqueued",
    });
    assert.dom(".desc.site-setting").hasTextContaining("Update in progress");

    await publishToMessageBus("/site_setting/default_tags_test/process", {
      status: "enqueued",
      progress: "10/100",
    });

    assert.dom(".desc.site-setting").hasTextContaining("Update in progress");
    assert.dom(".desc.site-setting").hasTextContaining("10/100");

    await publishToMessageBus("/site_setting/default_tags_test/process", {
      status: "completed",
    });
    assert.dom(".desc.site-setting").hasTextContaining("Update completed");
  });

  test("Doesn't shows update status for other site settings besides default_tags_test or default_categories_test", async function (assert) {
    await renderSetting({
      setting: "default_test",
      value: "",
      type: "tag_list",
    });

    await publishToMessageBus("/site_setting/default_tags_test/process", {
      status: "enqueued",
    });
    assert.dom(".desc.site-setting").doesNotExist();

    await publishToMessageBus("/site_setting/default_tags_test/process", {
      status: "completed",
    });
    assert.dom(".desc.site-setting").doesNotExist();
  });

  test("doesn't listen for job progress on unrelated settings", async function (assert) {
    await renderSetting({
      setting: "title",
      value: "",
      type: "string",
    });

    await publishToMessageBus("/site_setting/title/process", {
      status: "enqueued",
    });

    assert.dom(".desc.site-setting").doesNotExist();
  });

  test("theme rows don't register in the site setting change tracker", async function (assert) {
    const tracker = this.owner.lookup("service:site-setting-change-tracker");

    const themeSetting = ThemeSiteSettings.create({
      setting: "enable_welcome_banner",
      value: "true",
      default: "true",
      type: "bool",
    });
    this.themeSetting = themeSetting;
    this.theme = { id: 1, name: "Horizon" };

    await render(
      <template>
        <ThemeSiteSettingEditor
          @model={{this.theme}}
          @setting={{this.themeSetting}}
        />
      </template>
    );

    themeSetting.buffered.set("value", "false");
    await settled();

    assert
      .dom(".setting-controls .btn-success")
      .exists("the row itself still shows its save button");
    assert.strictEqual(
      tracker.count,
      0,
      "the dirty theme setting is not picked up by the site settings banner"
    );
  });

  test("renders theme translation rows without a setting name", async function (assert) {
    const translation = ThemeSettings.create({
      key: "theme_metadata.description",
      value: "A theme",
      default: "A theme",
      textarea: true,
    });
    this.translation = translation;
    this.theme = { id: 1, locale: "en" };

    await render(
      <template>
        <ThemeTranslation
          @model={{this.theme}}
          @translation={{this.translation}}
        />
      </template>
    );

    assert.dom(".setting textarea").hasValue("A theme");
  });

  test("doesn't display the save/cancel buttons when the selected value is returned to the current value", async function (assert) {
    await renderSetting({
      setting: "some_enum",
      value: "2",
      default: "1",
      type: "enum",
      valid_values: [
        { name: "Option 1", value: 1 },
        { name: "Option 2", value: 2 },
      ],
    });

    await fillIn(".form-kit__control-select", "1");

    assert
      .dom(".setting-controls .btn-success")
      .exists("the save button is shown after changing the value");
    assert
      .dom(".setting-controls .btn-danger")
      .exists("the cancel button is shown after changing the value");

    await fillIn(".form-kit__control-select", "2");

    assert
      .dom(".setting-controls .btn-success")
      .doesNotExist(
        "the save button is not shown after changing the value back to the original"
      );
    assert
      .dom(".setting-controls .btn-danger")
      .doesNotExist(
        "the cancel button is not shown after changing the value back to the original"
      );
  });
});

module(
  "Integration | Component | SiteSetting | Themeable Settings",
  function (hooks) {
    setupRenderingTest(hooks);

    test("disables input for themeable site settings", async function (assert) {
      this.site = this.container.lookup("service:site");
      this.site.set("user_themes", [
        { theme_id: 5, default: true, name: "Default Theme" },
      ]);

      await renderSetting({
        setting: "test_themeable_setting",
        value: "test value",
        type: "string",
        themeable: true,
      });

      assert.dom(".form-kit__control-input").hasAttribute("disabled", "");
      assert
        .dom(".setting-controls .btn-success")
        .doesNotExist("save button is not shown");
    });

    test("shows warning text for themeable site settings", async function (assert) {
      this.site = this.container.lookup("service:site");
      this.site.set("user_themes", [
        { theme_id: 5, default: true, name: "Default Theme" },
      ]);

      await renderSetting({
        setting: "test_themeable_setting",
        value: "test value",
        type: "string",
        themeable: true,
      });

      assert
        .dom(".setting-theme-warning")
        .exists("warning wrapper is displayed");

      assert
        .dom(".setting-theme-warning__text")
        .exists("warning text element is displayed");

      const expectedText = i18n(
        "admin.theme_site_settings.site_setting_warning",
        {
          basePath: "",
          defaultThemeName: "Default Theme",
          defaultThemeId: 5,
        }
      );

      assert.dom(".setting-theme-warning__text").includesHtml(expectedText);
    });

    test("shows notice for settings that depend on another setting", async function (assert) {
      await renderSetting({
        setting: "dependent_setting",
        value: "1",
        type: "integer",
        depends_on: ["parent_setting"],
        depends_on_humanized_names: ["Parent setting"],
      });

      assert
        .dom(".setting-depends-on-notice")
        .exists("notice wrapper is displayed");
      assert
        .dom(".setting-depends-on-notice__text")
        .includesText(
          "This setting is only applied when Parent setting is enabled"
        );
      assert
        .dom(".setting-depends-on-notice__text a")
        .hasAttribute(
          "href",
          "/admin/site_settings/category/all_results?filter=parent_setting"
        )
        .hasText("Parent setting");
    });

    test("uses value-based copy for settings that depend on another setting's value", async function (assert) {
      await renderSetting({
        setting: "dependent_setting",
        value: "1",
        type: "integer",
        depends_on: ["parent_setting"],
        depends_on_humanized_names: ["Parent setting"],
        depends_on_values: { parent_setting: ["include"] },
      });

      assert
        .dom(".setting-depends-on-notice__text")
        .includesText(
          "This setting only applies when Parent setting is set to a compatible value."
        );
    });

    test("links upcoming change dependencies to the Upcoming Changes page", async function (assert) {
      this.siteSettings.currentUserUpcomingChanges = { upcoming_parent: false };

      await renderSetting({
        setting: "dependent_setting",
        value: "1",
        type: "integer",
        depends_on: ["upcoming_parent", "ordinary_parent"],
        depends_on_humanized_names: ["Upcoming parent", "Ordinary parent"],
      });

      assert
        .dom(".setting-depends-on-notice__text a:nth-of-type(1)")
        .hasAttribute(
          "href",
          "/admin/config/upcoming-changes?changeNamesFilter=upcoming_parent",
          "a disabled upcoming change links to its filtered listing"
        );
      assert
        .dom(".setting-depends-on-notice__text a:nth-of-type(2)")
        .hasAttribute(
          "href",
          "/admin/site_settings/category/all_results?filter=ordinary_parent",
          "an ordinary dependency links to site settings"
        );
    });

    test("a dependent whose parent is off is muted but editable", async function (assert) {
      const parent = SiteSetting.create({
        setting: "parent_setting",
        value: "false",
        type: "bool",
      });
      const child = SiteSetting.create({
        setting: "dependent_setting",
        value: "1",
        type: "integer",
        depends_on: ["parent_setting"],
        depends_on_humanized_names: ["Parent setting"],
      });
      this.owner
        .lookup("service:admin-site-setting-store")
        .register([parent, child]);

      await render(
        <template><SiteSettingComponent @setting={{child}} /></template>
      );

      assert
        .dom("[data-setting='dependent_setting']")
        .hasClass("--not-in-effect");
      assert.dom("input[type='number']").isNotDisabled();
      assert
        .dom(".setting-depends-on-notice__text")
        .hasText("Not in effect: needs Parent setting, which is off.");
      assert
        .dom(".setting-depends-on-notice__text a")
        .hasAttribute(
          "href",
          "/admin/site_settings/category/all_results?filter=parent_setting"
        );
    });

    // parity: settings.depends-on.default.notice-always
    test("a dependent whose parent is on keeps the depends-on notice", async function (assert) {
      const parent = SiteSetting.create({
        setting: "parent_setting",
        value: "true",
        type: "bool",
      });
      const child = SiteSetting.create({
        setting: "dependent_setting",
        value: "1",
        type: "integer",
        depends_on: ["parent_setting"],
        depends_on_humanized_names: ["Parent setting"],
      });
      this.owner
        .lookup("service:admin-site-setting-store")
        .register([parent, child]);

      await render(
        <template><SiteSettingComponent @setting={{child}} /></template>
      );

      assert
        .dom("[data-setting='dependent_setting']")
        .doesNotHaveClass("--not-in-effect");
      assert
        .dom(".setting-depends-on-notice__text")
        .includesText(
          "This setting is only applied when Parent setting is enabled"
        );
    });

    test("turning a parent off names the dependents that won't apply", async function (assert) {
      await renderSetting({
        setting: "parent_setting",
        value: "true",
        type: "bool",
        dependents: [
          { setting: "child_one", humanized_name: "Child one" },
          {
            setting: "child_two",
            humanized_name: "Child two",
            depends_on_values: ["false"],
          },
        ],
      });

      assert.dom(".setting-dependents-notice").doesNotExist();

      await click("input[type='checkbox']");

      assert
        .dom(".setting-dependents-notice__text")
        .hasText(
          "Child one won't apply until this is back on. Its value is kept."
        );
      assert
        .dom(".setting-dependents-notice__text a")
        .hasAttribute(
          "href",
          "/admin/site_settings/category/all_results?filter=child_one"
        );
    });

    test("does not show the depends_on notice when setting has no dependencies", async function (assert) {
      await renderSetting({
        setting: "plain_setting",
        value: "1",
        type: "integer",
      });

      assert.dom(".setting-depends-on-notice").doesNotExist();
    });
  }
);

module(
  "Integration | Component | SiteSetting | file_size_restriction type",
  function (hooks) {
    setupRenderingTest(hooks);

    function renderMaxImageSizeSetting(value) {
      return renderSetting({
        setting: "max_image_size_kb",
        value,
        default: "1024",
        min: 512,
        max: 4096,
        type: "file_size_restriction",
      });
    }

    test("shows the reset button when the value has been changed from the default", async function (assert) {
      await renderMaxImageSizeSetting("2048");
      assert.dom(".setting-controls__undo").exists("reset button is shown");
    });

    test("doesn't show the reset button when the value is the same as the default", async function (assert) {
      await renderMaxImageSizeSetting("1024");
      assert
        .dom(".setting-controls__undo")
        .doesNotExist("reset button is not shown");
    });

    test("shows validation error when the value exceeds the max limit", async function (assert) {
      await renderMaxImageSizeSetting("1024");
      await fillIn(".file-size-input", "5000");

      assert.dom(".form-kit__errors").hasText(
        i18n("file_size_input.error.size_too_large", {
          provided_file_size: "4.9 GB",
          max_file_size: "4 MB",
        }),
        "validation error message is shown"
      );
      assert
        .dom(".setting-controls .btn-danger")
        .doesNotHaveAttribute("disabled");
    });

    test("shows validation error when the value is below the min limit", async function (assert) {
      await renderMaxImageSizeSetting("1000");
      await fillIn(".file-size-input", "100");

      assert.dom(".form-kit__errors").hasText(
        i18n("file_size_input.error.size_too_small", {
          provided_file_size: "100 KB",
          min_file_size: "512 KB",
        }),
        "validation error message is shown"
      );
      assert
        .dom(".setting-controls .btn-danger")
        .doesNotHaveAttribute("disabled");
    });

    test("cancelling pending changes resets the value and removes validation error", async function (assert) {
      await renderMaxImageSizeSetting("1000");

      await fillIn(".file-size-input", "100");
      assert.dom(".form-kit__errors").exists();

      await click(".setting-controls .btn-danger");
      assert
        .dom(".file-size-input")
        .hasValue("1000", "the value resets to the saved value");
      assert.dom(".form-kit__errors").doesNotExist();

      await fillIn(".file-size-input", "");
      assert
        .dom(".form-kit__errors")
        .doesNotExist("the cancelled error does not come back");
    });

    test("resetting to the default value changes the content of input field", async function (assert) {
      await renderMaxImageSizeSetting("1000");
      assert
        .dom(".file-size-input")
        .hasValue("1000", "the input field contains the custom value");

      await click(".setting-controls__undo");
      assert
        .dom(".file-size-input")
        .hasValue("1024", "the input field now contains the default value");

      assert
        .dom(".setting-controls__undo")
        .doesNotExist("the reset button is not shown");
      assert
        .dom(".setting-controls .btn-success")
        .exists("the save button is shown");
      assert
        .dom(".setting-controls .btn-danger")
        .exists("the cancel button is shown");
    });

    test("resetting to the default value changes the content of checkbox field", async function (assert) {
      await renderSetting({
        setting: "test_setting",
        value: "true",
        default: "false",
        type: "bool",
      });
      assert
        .dom("input[type=checkbox]")
        .isChecked("the checkbox contains the custom value");

      await click(".setting-controls__undo");
      assert
        .dom("input[type=checkbox]")
        .isNotChecked("the checkbox now contains the default value");

      assert
        .dom(".setting-controls__undo")
        .doesNotExist("the reset button is not shown");
      assert
        .dom(".setting-controls .btn-success")
        .exists("the save button is shown");
      assert
        .dom(".setting-controls .btn-danger")
        .exists("the cancel button is shown");
    });

    test("clearing the input field keeps the cancel button and clears the validation error", async function (assert) {
      await renderMaxImageSizeSetting("1000");

      await fillIn(".file-size-input", "100");
      assert.dom(".form-kit__errors").exists();

      await fillIn(".file-size-input", "");
      assert.dom(".form-kit__errors").doesNotExist();
      assert
        .dom(".setting-controls .btn-success")
        .exists("the save button is shown");
      assert
        .dom(".setting-controls .btn-danger")
        .exists("the cancel button is shown");
      assert
        .dom(".setting-controls .btn-danger")
        .doesNotHaveAttribute("disabled");

      await click(".setting-controls .btn-danger");
      assert.dom(".file-size-input").hasValue("1000");
      assert.dom(".form-kit__errors").doesNotExist();
      assert
        .dom(".setting-controls .btn-success")
        .doesNotExist("the save button is not shown");
      assert
        .dom(".setting-controls .btn-danger")
        .doesNotExist("the cancel button is shown");
    });
  }
);

module(
  "Integration | Component | SiteSetting | font-list type",
  function (hooks) {
    setupRenderingTest(hooks);

    const fonts = [
      { value: "arial", name: "Arial" },
      { value: "times_new_roman", name: "Times New Roman" },
    ];

    test("sets body-font-X classNames on each field choice", async function (assert) {
      await renderSetting({
        choices: fonts,
        setting: "base_font",
        type: "font_list",
        value: "arial",
      });
      const fontSelector = selectKit(".form-kit__field .font-selector");
      await fontSelector.expand();

      fonts.forEach((choice) => {
        const fontClass = `body-font-${choice.value.replace(/_/g, "-")}`;
        assert.true(
          fontSelector.rowByValue(choice.value).hasClass(fontClass),
          `has ${fontClass} CSS class`
        );
      });
    });
  }
);

module(
  "Integration | Component | SiteSetting | depends_behavior: hidden",
  function (hooks) {
    setupRenderingTest(hooks);

    hooks.beforeEach(function () {
      this.store = this.container.lookup("service:admin-site-setting-store");
      this.parent = SiteSetting.create({
        setting: "parent_flag",
        value: "false",
        default: "false",
        type: "bool",
      });
      this.child = SiteSetting.create({
        setting: "child_value",
        value: "5",
        default: "5",
        type: "integer",
        depends_on: ["parent_flag"],
        depends_behavior: "hidden",
      });
    });

    test("child renders disabled when parent is falsy", async function (assert) {
      this.store.register([this.parent, this.child]);

      await render(
        <template><SiteSettingComponent @setting={{this.child}} /></template>
      );

      assert
        .dom("[data-setting='child_value']")
        .hasClass("disabled-by-dependency");
      assert.dom("input[type='number']").hasAttribute("disabled");
    });

    test("child renders enabled when parent is truthy", async function (assert) {
      this.parent.value = "true";
      this.store.register([this.parent, this.child]);

      await render(
        <template><SiteSettingComponent @setting={{this.child}} /></template>
      );

      assert
        .dom("[data-setting='child_value']")
        .hasNoClass("disabled-by-dependency");
      assert.dom("input[type='number']").doesNotHaveAttribute("disabled");
    });

    test("toggling parent reactively flips child disabled and latches revealed", async function (assert) {
      this.store.register([this.parent, this.child]);

      await render(
        <template>
          <SiteSettingComponent @setting={{this.parent}} />
          <SiteSettingComponent @setting={{this.child}} />
        </template>
      );

      assert.false(this.store.isRevealed(this.child));
      assert
        .dom("[data-setting='child_value']")
        .hasClass("disabled-by-dependency");

      await click("[data-setting='parent_flag'] input[type=checkbox]");
      assert.true(
        this.store.isRevealed(this.child),
        "revealed latched on toggle-on"
      );
      assert
        .dom("[data-setting='child_value']")
        .hasNoClass("disabled-by-dependency");

      await click("[data-setting='parent_flag'] input[type=checkbox]");
      assert.true(this.store.isRevealed(this.child), "revealed stays latched");
      assert
        .dom("[data-setting='child_value']")
        .hasClass("disabled-by-dependency", "disabled again, not re-hidden");
    });

    test("resetting parent to a truthy default latches revealed", async function (assert) {
      this.parent.default = "true";
      this.store.register([this.parent, this.child]);

      await render(
        <template>
          <SiteSettingComponent @setting={{this.parent}} />
          <SiteSettingComponent @setting={{this.child}} />
        </template>
      );

      await click("[data-setting='parent_flag'] .setting-controls__undo");

      assert.true(this.store.isRevealed(this.child));
      assert
        .dom("[data-setting='child_value']")
        .hasNoClass("disabled-by-dependency");
    });
  }
);

module(
  "Integration | Component | SiteSetting | ip_address list type",
  function (hooks) {
    setupRenderingTest(hooks);

    hooks.beforeEach(async function () {
      const setting = SiteSetting.create({
        setting: "api_key_default_allowed_ips",
        value: "0.0.0.0/0|::/0",
        default: "0.0.0.0/0|::/0",
        type: "list",
        list_type: "ip_address",
        requires_confirmation: "simple",
      });
      this.body = captureSave(setting.setting);
      pretender.get("/admin/api/keys.json", () =>
        response({ total_keys_using_default: 2 })
      );
      this.alert = sinon
        .stub(this.owner.lookup("service:dialog"), "alert")
        .callsFake(({ buttons }) => buttons[0].action());
      await render(
        <template>
          <SiteSettingComponent @setting={{setting}} />
          <AdminSiteSettingsChangesBanner />
        </template>
      );
    });

    test("validates before saving the row and confirms the corrected draft", async function (assert) {
      await fillIn(".ip-address-list__input", "default");
      await click(".setting-controls__ok");

      assert.false(this.alert.called, "skips confirmation");
      assert.dom(".ip-address-list__error").doesNotExist("no duplicate error");
      assert.dom(".validation-error:not(.hidden)").hasText(
        i18n("admin.site_settings.ip_address_list.invalid_entry", {
          entry: "default",
        }),
        "identifies the offending entry"
      );

      await fillIn(".ip-address-list__input", "198.51.100.0/24");
      assert
        .dom(".validation-error:not(.hidden)")
        .doesNotExist("clears the error on correction");
      await click(".setting-controls__ok");
      assert.true(this.alert.calledOnce, "asks before saving");
      assert.strictEqual(
        this.body.api_key_default_allowed_ips,
        "0.0.0.0/0|::/0|198.51.100.0/24",
        "saves the pending address without Enter"
      );
    });

    test("edits a saved list that uses commas and newlines", async function (assert) {
      await clearRender();
      await renderSetting({
        setting: "test_ip_allowlist",
        value: "192.0.2.1, 198.51.100.0/24\n2001:db8::/32",
        type: "list",
        list_type: "ip_address",
      });
      const body = captureSave("test_ip_allowlist");
      const row = '[data-setting="test_ip_allowlist"]';
      assert
        .dom(`${row} .ip-address-list__item`)
        .exists({ count: 3 }, "shows each saved entry separately");

      await click(`${row} .ip-address-list__remove`);
      await click(`${row} .setting-controls__ok`);

      assert.strictEqual(
        body.test_ip_allowlist,
        "198.51.100.0/24|2001:db8::/32",
        "saves the remaining entries with pipe separators"
      );
    });

    test("allows saving an empty list after confirmation", async function (assert) {
      await click(".ip-address-list__remove");
      await click(".ip-address-list__remove");
      await click(".setting-controls__ok");

      assert.true(this.alert.calledOnce, "asks before clearing the list");
      assert.strictEqual(
        this.body.api_key_default_allowed_ips,
        "",
        "saves an empty wire string"
      );
    });

    for (const [mode, selector] of [
      ["inline", ".setting-controls__ok"],
      ["bulk", ".d-floating-control-bar .btn-primary"],
    ]) {
      test(`${mode} save submits the allowlist that was confirmed and keeps later edits`, async function (assert) {
        let pending;
        pretender.get(
          "/admin/api/keys.json",
          (request) => {
            pending = request;
            return response({ total_keys_using_default: 2 });
          },
          true
        );
        let submitted;
        if (mode === "bulk") {
          pretender.put("/admin/site_settings/bulk_update.json", (request) => {
            submitted = new URLSearchParams(request.requestBody).get(
              "settings[api_key_default_allowed_ips][value]"
            );
            return response({ success: "OK" });
          });
        }

        await click(".ip-address-list__remove");
        const saving = click(selector);
        await waitUntil(() => pending);
        try {
          find(".ip-address-list__remove").click();
          await waitUntil(() => !find(".ip-address-list__remove"));
        } finally {
          pretender.resolve(pending);
          await saving;
        }

        assert.true(this.alert.calledOnce, "asks about the submitted policy");
        assert.strictEqual(
          mode === "inline" ? this.body.api_key_default_allowed_ips : submitted,
          "::/0",
          "writes the confirmed nonempty list"
        );
        assert
          .dom(".ip-address-list__item")
          .doesNotExist("keeps the newer empty draft visible");
        assert
          .dom(".setting-controls__ok")
          .exists("the newer draft can still be saved separately");
      });
    }

    for (const [first, second, expected] of [
      [".setting-controls__ok", ".d-floating-control-bar .btn-primary", "row"],
      [
        ".d-floating-control-bar .btn-primary",
        ".setting-controls__ok",
        "banner",
      ],
    ]) {
      test(`${expected} save prevents a second confirmation while counting affected keys`, async function (assert) {
        let pending;
        let countRequests = 0;
        pretender.get(
          "/admin/api/keys.json",
          (request) => {
            countRequests++;
            if (countRequests === 1) {
              pending = request;
            }
            return response({ total_keys_using_default: 2 });
          },
          () => countRequests === 1
        );
        const writes = [];
        pretender.put(
          "/admin/site_settings/api_key_default_allowed_ips",
          () => {
            writes.push("row");
            return response({ success: "OK" });
          }
        );
        pretender.put("/admin/site_settings/bulk_update.json", () => {
          writes.push("banner");
          return response({ success: "OK" });
        });

        await click(".ip-address-list__remove");
        const saving = click(first);
        await waitUntil(() => pending);
        try {
          find(second).click();
        } finally {
          pretender.resolve(pending);
          await saving;
        }

        assert.strictEqual(countRequests, 1, "counts affected keys only once");
        assert.true(this.alert.calledOnce, "shows only one confirmation");
        assert.deepEqual(writes, [expected], "only the first save submits");
      });
    }

    test("banner discard is disabled during a row save and re-enabled on cancellation", async function (assert) {
      let pending;
      pretender.get(
        "/admin/api/keys.json",
        (request) => {
          pending = request;
          return response({ total_keys_using_default: 2 });
        },
        true
      );
      this.alert.callsFake(({ didCancel }) => didCancel());
      const discard = ".d-floating-control-bar .btn-default";

      await click(".ip-address-list__remove");
      const saving = click(".setting-controls__ok");
      await waitUntil(() => pending);
      try {
        assert
          .dom(discard)
          .isDisabled("cannot discard while the row is saving");
      } finally {
        pretender.resolve(pending);
        await saving;
      }

      assert.deepEqual(this.body, {}, "cancellation sends no update");
      assert
        .dom(discard)
        .isNotDisabled("can discard the draft after cancellation");
      await click(discard);
      assert
        .dom(".ip-address-list__item")
        .exists({ count: 2 }, "restores both saved entries");
    });

    test("a row that leaves the page while the affected-key count loads cancels its save", async function (assert) {
      const counts = [];
      pretender.get(
        "/admin/api/keys.json",
        (request) => {
          counts.push(request);
          return response({ total_keys_using_default: 2 });
        },
        true
      );
      const attrs = {
        setting: "api_key_default_allowed_ips",
        value: "0.0.0.0/0|::/0",
        default: "0.0.0.0/0|::/0",
        type: "list",
        list_type: "ip_address",
        requires_confirmation: "simple",
      };
      const current = tracked(SiteSetting.create(attrs));
      const shown = tracked(true);
      await clearRender();
      await render(
        <template>
          {{#if shown.value}}
            <SiteSettingComponent @setting={{current.value}} />
          {{/if}}
        </template>
      );
      // `settled` would wait on the held count requests
      const rendered = () => new Promise((resolve) => setTimeout(resolve));

      find(".ip-address-list__remove").click();
      await rendered();
      find(".setting-controls__ok").click();
      await waitUntil(() => counts.length === 1);

      // like switching to the keys tab and back, which reloads the setting
      shown.value = false;
      await rendered();
      current.value = SiteSetting.create(attrs);
      shown.value = true;
      await rendered();
      findAll(".ip-address-list__remove")[1].click();
      await rendered();
      find(".setting-controls__ok").click();
      await waitUntil(() => counts.length === 2);

      pretender.resolve(counts[0]);
      await rendered();
      assert.false(this.alert.called, "the departed row asks nothing");

      pretender.resolve(counts[1]);
      await settled();
      assert.true(this.alert.calledOnce, "the current row asks once");
      assert.strictEqual(
        this.body.api_key_default_allowed_ips,
        "0.0.0.0/0",
        "only the current row's draft is saved"
      );
      assert.false(
        current.value.isSaving,
        "the current row is not left saving"
      );
    });

    test("bulk save validates before confirmation and cancelling resets the draft", async function (assert) {
      await fillIn(".ip-address-list__input", "bogus");
      await click(".d-floating-control-bar .btn-primary");
      assert.false(this.alert.called, "skips confirmation");
      assert.dom(".validation-error:not(.hidden)").includesText("bogus");
      await click(".setting-controls__cancel");

      assert.dom(".ip-address-list__input").hasValue("", "clears the draft");
      assert
        .dom(".ip-address-list__item")
        .exists({ count: 2 }, "restores saved entries");
      assert
        .dom(".validation-error:not(.hidden)")
        .doesNotExist("clears the validation error");
    });
  }
);
