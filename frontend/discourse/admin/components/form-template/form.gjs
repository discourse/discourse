import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { service } from "@ember/service";
import FormTemplateValidationOptionsModal from "discourse/admin/components/modal/form-template-validation-options";
import { templateFormFields } from "discourse/admin/lib/template-form-fields";
import FormTemplate from "discourse/admin/models/form-template";
import CodeEditor from "discourse/components/code-editor";
import Form from "discourse/components/form";
import FormTemplateFormPreview from "discourse/components/modal/form-template-form-preview";
import { popupAjaxError } from "discourse/lib/ajax-error";
import { deepEqual } from "discourse/lib/object";
import DButton from "discourse/ui-kit/d-button";
import DTextField from "discourse/ui-kit/d-text-field";
import { i18n } from "discourse-i18n";
import Localizations, { baseLocale } from "./localizations.gjs";

const OUTPUT_ANSWER_EXAMPLE = "{{ answers.name }}";
const TRANSLATABLE_COPY = ["label", "description", "placeholder", "none_label"];

function hasEntries(value) {
  return (
    value &&
    typeof value === "object" &&
    !Array.isArray(value) &&
    Object.keys(value).length > 0
  );
}

function isNonBlankString(value) {
  return typeof value === "string" && value.trim().length > 0;
}

function fieldIdKey(id) {
  if (isNonBlankString(id)) {
    return id;
  }
  if (Number.isFinite(id)) {
    return String(id);
  }
  return null;
}

function translationStarter(fields) {
  if (!Array.isArray(fields)) {
    return "";
  }

  const overlay = Object.fromEntries(
    fields.flatMap((field) => {
      const idKey = fieldIdKey(field?.id);
      if (!idKey) {
        return [];
      }

      const choiceField = ["dropdown", "multi-select"].includes(field.type);
      const keys = ["label", "description"];
      if (["input", "textarea", "composer"].includes(field.type)) {
        keys.push("placeholder");
      }
      if (choiceField || field.type === "tag-chooser") {
        keys.push("none_label");
      }

      const copy = Object.fromEntries(
        keys
          .map((key) => [key, field.attributes?.[key]])
          .filter(([, value]) => isNonBlankString(value))
      );
      if (choiceField && !field.tag_group && Array.isArray(field.choices)) {
        const choices = Object.fromEntries(
          field.choices
            .filter(
              (value) =>
                isNonBlankString(value) ||
                Number.isFinite(value) ||
                typeof value === "boolean"
            )
            .map((value) => [String(value), String(value)])
        );
        if (hasEntries(choices)) {
          copy.choices = choices;
        }
      }
      return hasEntries(copy) ? [[idKey, copy]] : [];
    })
  );
  return hasEntries(overlay) ? JSON.stringify(overlay, null, 2) : "";
}

function isTranslationOverlay(value) {
  return (
    hasEntries(value) &&
    Object.values(value).every(
      (field) =>
        hasEntries(field) &&
        Object.entries(field).every(([key, text]) =>
          key === "choices"
            ? hasEntries(text) && Object.values(text).every(isNonBlankString)
            : TRANSLATABLE_COPY.includes(key) && isNonBlankString(text)
        )
    )
  );
}

export default class FormTemplateForm extends Component {
  @service router;
  @service dialog;
  @service modal;
  @service siteSettings;

  @tracked formSubmitted = false;
  @tracked templateContent = this.args.model?.template || "";
  @tracked processedTemplateContent = "";
  @tracked templateName = this.args.model?.name || "";

  @tracked showFormTemplateFormPreview;
  @tracked localizationErrors = {};
  @tracked localizationRows = (this.args.model?.localizations ?? []).map(
    (localization) => ({
      key: `saved-${localization.id}`,
      locale: localization.locale,
      text: JSON.stringify(localization.translations, null, 2),
      original: localization,
    })
  );
  @tracked
  sourceLocale = this.args.model?.id
    ? this.args.model.locale
    : this.siteSettings.default_locale;

  outputLanguageOptions = {
    base: "text",
    scope: { answers: {} },
    filters: ["default", "join"],
    tags: [
      "#",
      "assign",
      "break",
      "capture",
      "case",
      "comment",
      "continue",
      "cycle",
      "decrement",
      "echo",
      "for",
      "if",
      "ifchanged",
      "increment",
      "liquid",
      "raw",
      "tablerow",
      "unless",
    ],
  };
  outputData = { outputTemplate: this.args.model?.output_template || "" };
  isEditing = this.args.model?.id ? true : false;

  quickInsertFields = [
    {
      type: "checkbox",
      icon: "square-check",
    },
    {
      type: "input",
      icon: "grip-lines",
    },
    {
      type: "textarea",
      icon: "align-left",
    },
    {
      type: "dropdown",
      icon: "circle-chevron-down",
    },
    {
      type: "upload",
      icon: "cloud-arrow-up",
    },
    {
      type: "multiselect",
      icon: "bullseye",
    },
    {
      type: "tagchooser",
      icon: "bullseye",
    },
    {
      type: "composer",
      icon: "fab-markdown",
    },
  ];

  #nextLocalizationKey = 0;
  #outputForm = null;
  #removedLocalizations = [];

  get outputAnswerExample() {
    return OUTPUT_ANSWER_EXAMPLE;
  }

  get outputPlaceholder() {
    return `## ${OUTPUT_ANSWER_EXAMPLE}`;
  }

  get disablePreviewButton() {
    return Boolean(!this.templateName.length || !this.templateContent.length);
  }

  get disableSubmitButton() {
    return (
      Boolean(!this.templateName.length || !this.templateContent.length) ||
      this.formSubmitted
    );
  }

  get showLocalizations() {
    return this.siteSettings.content_localization_enabled;
  }

  @action
  async addLocalization() {
    const { load } = await import("js-yaml");
    if (this.isDestroying) {
      return;
    }

    let text = "";
    try {
      text = translationStarter(load(this.templateContent));
    } catch {
      // A template being edited may not be valid YAML yet.
    }

    this.localizationRows = [
      ...this.localizationRows,
      { key: `new-${this.#nextLocalizationKey++}`, locale: null, text },
    ];
  }

  @action
  removeLocalization(row) {
    if (row.original) {
      this.#removedLocalizations.push({ id: row.original.id, _destroy: true });
    }
    this.localizationRows = this.localizationRows.filter(
      ({ key }) => key !== row.key
    );
  }

  @action
  updateLocalization(key, property, value) {
    this.localizationRows = this.localizationRows.map((row) =>
      row.key === key ? { ...row, [property]: value } : row
    );
    if (this.localizationErrors[key]) {
      this.localizationErrors = { ...this.localizationErrors, [key]: null };
    }
  }

  @action
  registerOutputForm(api) {
    this.#outputForm = api;
  }

  @action
  onSubmit() {
    if (this.formSubmitted) {
      return;
    }

    const postData = {
      name: this.templateName,
      template: this.templateContent,
      output_template: this.#outputForm?.get("outputTemplate") || "",
    };

    if (this.isEditing) {
      postData.id = this.args.model.id;
    }

    if (this.showLocalizations) {
      const localizations = this.#localizationChanges();
      if (!localizations) {
        return;
      }
      if (localizations.length) {
        postData.localizations = localizations;
      }
      if (this.sourceLocale && this.sourceLocale !== this.args.model?.locale) {
        postData.locale = this.sourceLocale;
      }
    }

    this.formSubmitted = true;
    FormTemplate.createOrUpdateTemplate(postData)
      .then(() => {
        this.formSubmitted = false;
        this.#outputForm?.reset();
        this.router.transitionTo("adminCustomizeFormTemplates.index");
      })
      .catch((e) => {
        popupAjaxError(e);
        this.formSubmitted = false;
      });
  }

  @action
  onCancel() {
    this.router.transitionTo("adminCustomizeFormTemplates.index");
  }

  @action
  onDelete() {
    return this.dialog.deleteConfirm({
      title: i18n("admin.form_templates.delete_confirm"),
      didConfirm: () => {
        FormTemplate.deleteTemplate(this.args.model.id)
          .then(() => {
            this.router.transitionTo("adminCustomizeFormTemplates.index");
          })
          .catch(popupAjaxError);
      },
    });
  }

  @action
  onInsertField(type) {
    const structure = templateFormFields.find((v) => v.type === type).structure;

    if (this.templateContent.length === 0) {
      this.templateContent += structure;
    } else {
      this.templateContent += `\n${structure}`;
    }
  }

  @action
  showValidationOptionsModal() {
    return this.modal.show(FormTemplateValidationOptionsModal);
  }

  @action
  showPreview() {
    const data = {
      name: this.templateName,
      template: this.templateContent,
      output_template: this.#outputForm?.get("outputTemplate") || "",
    };

    if (this.isEditing) {
      data["id"] = this.args.model.id;
    }

    FormTemplate.validateTemplate(data)
      .then(({ form_template }) => {
        this.processedTemplateContent = form_template.template;
        this.showFormTemplateFormPreview = true;
      })
      .catch(popupAjaxError);
  }

  #localizationChanges() {
    const changes = [...this.#removedLocalizations];
    const errors = {};

    for (const { key, locale, text, original } of this.localizationRows) {
      if (
        !locale ||
        !this.sourceLocale ||
        baseLocale(locale) === baseLocale(this.sourceLocale)
      ) {
        errors[key] = i18n(
          "admin.form_templates.localizations.invalid_language"
        );
        continue;
      }

      if (
        this.localizationRows.some(
          (row) => row.key !== key && row.locale === locale
        )
      ) {
        errors[key] = i18n(
          "admin.form_templates.localizations.duplicate_language"
        );
        continue;
      }

      if (
        original?.locale === locale &&
        text === JSON.stringify(original.translations, null, 2)
      ) {
        continue;
      }

      let translations;
      try {
        translations = JSON.parse(text);
      } catch {
        // The overlay shape check handles invalid and blank JSON together.
      }

      // Formatting alone must not revalidate an otherwise untouched overlay.
      if (
        original?.locale === locale &&
        deepEqual(original.translations, translations)
      ) {
        continue;
      }

      if (!isTranslationOverlay(translations)) {
        errors[key] = i18n(
          "admin.form_templates.localizations.invalid_translations"
        );
      } else {
        changes.push({
          ...(original && { id: original.id }),
          locale,
          translations,
        });
      }
    }

    this.localizationErrors = errors;
    return Object.keys(errors).length ? null : changes;
  }

  <template>
    <div class="form-templates__form">
      <div class="control-group">
        <label for="template-name">
          {{i18n "admin.form_templates.new_template_form.name.label"}}
        </label>
        <DTextField
          class="form-templates__form-name-input"
          @name="template-name"
          @placeholderKey="admin.form_templates.new_template_form.name.placeholder"
          @value={{this.templateName}}
        />
      </div>
      <div class="control-group form-templates__editor">
        <div class="form-templates__quick-insert-field-buttons">
          <span>
            {{i18n "admin.form_templates.quick_insert_fields.add_new_field"}}
          </span>
          {{#each this.quickInsertFields as |field|}}
            <DButton
              class="btn-flat btn-icon-text quick-insert-{{field.type}}"
              @action={{fn this.onInsertField field.type}}
              @icon={{field.icon}}
              @label="admin.form_templates.quick_insert_fields.{{field.type}}"
            />
          {{/each}}
          <DButton
            class="btn-flat btn-icon-text form-templates__validations-modal-button"
            @action={{this.showValidationOptionsModal}}
            @icon="circle-check"
            @label="admin.form_templates.validations_modal.button_title"
          />
        </div>
        <DButton
          class="btn-default form-templates__preview-button"
          @action={{this.showPreview}}
          @disabled={{this.disablePreviewButton}}
          @icon="eye"
          @label="admin.form_templates.new_template_form.preview"
        />
      </div>

      <div class="control-group">
        <CodeEditor
          class="form-templates__structure-editor"
          @language="yaml"
          @onChange={{fn (mut this.templateContent)}}
          @value={{this.templateContent}}
        />
      </div>

      <Form
        @data={{this.outputData}}
        @onRegisterApi={{this.registerOutputForm}}
        as |form|
      >
        <form.Field
          @description={{i18n
            "admin.form_templates.new_template_form.output.description"
            example=this.outputAnswerExample
          }}
          @name="outputTemplate"
          @title={{i18n "admin.form_templates.new_template_form.output.label"}}
          @type="custom"
          as |field|
        >
          <field.Control>
            <CodeEditor
              class="form-templates__output-editor"
              @describedBy={{field.describedBy}}
              @disabled={{field.disabled}}
              @inputId={{field.id}}
              @invalid={{if field.error true}}
              @labelledBy={{field.labelId}}
              @language="liquid"
              @languageOptions={{this.outputLanguageOptions}}
              @lineWrapping={{true}}
              @onChange={{field.set}}
              @placeholder={{this.outputPlaceholder}}
              @resizable={{true}}
              @value={{field.value}}
            />
          </field.Control>
        </form.Field>
      </Form>

      {{#if this.showLocalizations}}
        <Localizations
          @errors={{this.localizationErrors}}
          @localizations={{this.localizationRows}}
          @onAdd={{this.addLocalization}}
          @onChange={{this.updateLocalization}}
          @onRemove={{this.removeLocalization}}
          @onSourceLocaleChange={{fn (mut this.sourceLocale)}}
          @originalSourceLocale={{@model.locale}}
          @sourceLocale={{this.sourceLocale}}
        />
      {{/if}}

      <div class="footer-buttons">
        <DButton
          class="btn-primary"
          @action={{this.onSubmit}}
          @disabled={{this.disableSubmitButton}}
          @icon="check"
          @label="admin.form_templates.new_template_form.submit"
        />

        <DButton
          class="btn-default"
          @action={{this.onCancel}}
          @icon="xmark"
          @label="admin.form_templates.new_template_form.cancel"
        />

        {{#if this.isEditing}}
          <DButton
            class="btn-danger"
            @action={{this.onDelete}}
            @icon="trash-can"
            @label="admin.form_templates.view_template.delete"
          />
        {{/if}}
      </div>
    </div>

    {{#if this.showFormTemplateFormPreview}}
      <FormTemplateFormPreview
        @closeModal={{fn (mut this.showFormTemplateFormPreview) false}}
        @content={{this.processedTemplateContent}}
      />
    {{/if}}
  </template>
}
