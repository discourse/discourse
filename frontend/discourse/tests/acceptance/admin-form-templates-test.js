import { click, currentURL, fillIn, visit } from "@ember/test-helpers";
import { test } from "qunit";
import pretender, {
  parsePostData,
  response,
} from "discourse/tests/helpers/create-pretender";
import formKit from "discourse/tests/helpers/form-kit-helper";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";
import { i18n } from "discourse-i18n";

const LINK =
  ".sidebar-section[data-section-name='admin-appearance'] .sidebar-section-link[data-link-name='admin_customize_form_templates']";

acceptance("Admin | Form templates | sidebar link", function (needs) {
  needs.user({ admin: true });
  needs.settings({ enable_form_templates: true });

  // parity: form-templates.sidebar-link
  test("is listed when form templates are enabled", async function (assert) {
    await visit("/admin");
    await click(".sidebar-toggle-all-sections");

    assert.dom(LINK).exists();
  });
});

acceptance("Admin | Form templates | sidebar link disabled", function (needs) {
  needs.user({ admin: true });
  needs.settings({ enable_form_templates: false });

  // parity: form-templates.sidebar-link.disabled
  test("is hidden when form templates are disabled", async function (assert) {
    await visit("/admin");
    await click(".sidebar-toggle-all-sections");

    assert
      .dom(
        ".sidebar-section[data-section-name='admin-appearance'] .sidebar-section-link"
      )
      .exists("the section is expanded");
    assert.dom(LINK).doesNotExist();
  });
});

acceptance("Admin | Form templates | pages", function (needs) {
  const LIST = "/admin/customize/form-templates";
  const EDIT = `${LIST}/1`;
  const TRANSLATIONS = `${EDIT}/translations`;
  let deleted;
  let templates;

  needs.user({ admin: true });
  needs.settings({
    enable_form_templates: true,
    content_localization_enabled: true,
    default_locale: "en",
    available_locales: [
      { value: "en", name: "English" },
      { value: "fr", name: "Français" },
      { value: "ja", name: "日本語" },
    ],
    available_content_localization_locales: [
      { value: "en", name: "English" },
      { value: "fr", name: "Français" },
      { value: "ja", name: "日本語" },
    ],
  });
  needs.site({
    categories: [{ id: 7, name: "Bugs", slug: "bugs", form_template_ids: [1] }],
  });
  needs.hooks.beforeEach(() => {
    deleted = [];
    templates = [{ id: 1, name: "Bug report", template: "- type: input" }];
  });
  needs.pretender((server, helper) => {
    const translations = (localizations) => ({
      form_template: {
        id: 1,
        name: "Bug report",
        locale: "en",
        items: [
          { field_id: null, attribute: "name", source: "Bug report" },
          {
            field_id: "device",
            field_label: "Device",
            attribute: "label",
            source: "Device",
          },
        ],
        localizations,
      },
    });
    server.get(`${LIST}.json`, () =>
      helper.response({ form_templates: templates })
    );
    server.get(`${LIST}/1.json`, () =>
      helper.response({ form_template: templates[0] })
    );
    server.delete(`${LIST}/1.json`, () => {
      deleted.push("template");
      templates = [];
      return helper.response({ success: "OK" });
    });
    server.get(`${TRANSLATIONS}.json`, () =>
      helper.response(
        translations([
          {
            locale: "fr",
            entries: [
              {
                field_id: "device",
                attribute: "label",
                source: "Device",
                text: "Appareil",
              },
            ],
          },
        ])
      )
    );
    server.put(`${TRANSLATIONS}/ja.json`, (request) => {
      const { source_locale } = parsePostData(request.requestBody);
      return helper.response(422, { errors: [`Not from ${source_locale}`] });
    });
    server.delete(`${TRANSLATIONS}/fr.json`, () => {
      deleted.push("translation");
      return helper.response(translations([]));
    });
  });

  // parity: form-templates.list.delete
  test("deletes a template from its row after a confirmation", async function (assert) {
    await visit(LIST);
    await click(".btn-delete-template");
    await click(".dialog-footer .btn-default");
    assert.deepEqual(deleted, []);

    await click(".btn-delete-template");
    await click(".dialog-footer .btn-danger");

    assert.deepEqual(deleted, ["template"]);
    assert.dom(".btn-delete-template").doesNotExist();
  });

  // parity: form-templates.edit.delete
  test("deletes a template from its edit page", async function (assert) {
    await visit(EDIT);
    await click(".footer-buttons .btn-danger");
    await click(".dialog-footer .btn-danger");

    assert.deepEqual(deleted, ["template"]);
    assert.strictEqual(currentURL(), LIST);
  });

  // parity: form-templates.edit.unsaved-changes
  test("leaving with unsaved changes asks first, Cancel doesn't", async function (assert) {
    await visit(EDIT);
    await fillIn(".form-templates__form-name-input", "Crash report");
    await click(".form-templates__tab-translations a");

    assert.dom(".dialog-body").hasText(i18n("form_kit.dirty_form"));
    await click(".dialog-footer .btn-default");
    assert.strictEqual(currentURL(), EDIT);

    await click(".footer-buttons .btn-default");
    assert.dom(".dialog-body").doesNotExist();
    assert.strictEqual(currentURL(), LIST);
  });

  // parity: form-templates.edit.discard
  test("unsaved changes can be discarded", async function (assert) {
    await visit(EDIT);
    await fillIn(".form-templates__form-name-input", "Crash report");
    await click(".form-templates__tab-translations a");
    await click(".dialog-footer .btn-primary");

    assert.strictEqual(currentURL(), TRANSLATIONS);
  });

  // parity: form-templates.edit.insert-field
  // parity: form-templates.edit.save.refused
  test("a new field goes below the others, and a refused template says why", async function (assert) {
    pretender.put(`${LIST}/1.json`, ({ requestBody }) => {
      const { template } = parsePostData(requestBody);
      assert.step(template.split("\n").slice(0, 2).join(" | "));
      return response(422, { errors: ["Ids must differ"] });
    });
    await visit(EDIT);
    await click(".quick-insert-checkbox");
    await click(".footer-buttons .btn-primary");

    assert.verifySteps(["- type: input | - type: checkbox"]);
    assert.dom(".dialog-body").includesText("Ids must differ");
    assert.strictEqual(currentURL(), EDIT);
  });

  // parity: form-templates.preview.refused
  test("a template that can't be previewed says why", async function (assert) {
    pretender.get(`${LIST}/preview.json`, () =>
      response(422, { errors: ["Ids are missing"] })
    );
    await visit(EDIT);
    await click(".form-templates__preview-button");

    assert.dom(".dialog-body").includesText("Ids are missing");
    assert.dom(".form-template-form-preview-modal").doesNotExist();
  });

  // parity: form-templates.translations.delete
  test("deletes a translation after a confirmation", async function (assert) {
    await visit(TRANSLATIONS);
    assert.form().field("item_1").hasValue("Appareil");

    await click(".form-template-translations__form .btn-danger");
    await click(".dialog-footer .btn-danger");

    assert.deepEqual(deleted, ["translation"]);
    assert.form().field("item_1").hasNoValue();
    assert
      .dom(".form-template-translations__form .btn-danger")
      .doesNotExist("nothing is left to delete");
  });

  // parity: form-templates.translations.source-language
  test("the original language can't also be the one translated to", async function (assert) {
    await visit(TRANSLATIONS);
    await formKit().field("item_1").fillIn("Téléphone");
    await fillIn("#form-template-source-locale", "fr");

    assert.dom(".dialog-body").hasText(i18n("form_kit.dirty_form"));
    await click(".dialog-footer .btn-default");
    assert.dom("#form-template-source-locale").hasValue("en");
    assert.form().field("item_1").hasValue("Téléphone");

    await fillIn("#form-template-source-locale", "fr");
    await click(".dialog-footer .btn-primary");
    assert.dom("#form-template-source-locale").hasValue("fr");
    assert.dom(".form-template-translations__form").doesNotExist();
    assert
      .dom("#form-template-target-locale option[value=fr]")
      .doesNotExist("French is the original now");
  });

  // parity: form-templates.translations.refused
  test("a refused translation says why and keeps the text", async function (assert) {
    await visit(TRANSLATIONS);
    await fillIn("#form-template-target-locale", "ja");
    await formKit().field("item_1").fillIn("端末");
    await formKit().submit();

    assert.dom(".dialog-body").includesText("Not from en");
    assert.form().field("item_1").hasValue("端末");
  });
});
