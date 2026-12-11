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
import ComboBox from "discourse/select-kit/components/combo-box";
import DButton from "discourse/ui-kit/d-button";
import DTextField from "discourse/ui-kit/d-text-field";
import { i18n } from "discourse-i18n";

const OUTPUT_ANSWER_EXAMPLE = "{{ answers.name }}";

export default class FormTemplateForm extends Component {
  @service router;
  @service dialog;
  @service modal;
  @service siteSettings;

  @tracked formSubmitted = false;
  @tracked templateContent = this.args.model?.template || "";
  @tracked processedTemplateContent = "";
  @tracked sourceLocale = this.args.model?.locale;
  @tracked templateName = this.args.model?.name || "";

  @tracked showFormTemplateFormPreview;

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
  #outputForm = null;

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

  @action
  registerOutputForm(api) {
    this.#outputForm = api;
  }

  @action
  onSubmit() {
    if (!this.formSubmitted) {
      this.formSubmitted = true;
    }

    const postData = {
      name: this.templateName,
      template: this.templateContent,
      output_template: this.#outputForm?.get("outputTemplate") || "",
    };

    if (this.siteSettings.content_localization_enabled) {
      postData.locale = this.sourceLocale ?? "";
    }

    if (this.isEditing) {
      postData["id"] = this.args.model.id;
    }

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
  changeSourceLocale(locale) {
    this.sourceLocale = locale;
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
      {{#if this.siteSettings.content_localization_enabled}}
        <div class="control-group">
          <label for="form-template-source-locale">
            {{i18n "admin.form_templates.translations.source_language"}}
          </label>
          <ComboBox
            @content={{this.siteSettings.available_locales}}
            @id="form-template-source-locale"
            @onChange={{this.changeSourceLocale}}
            @options={{hash
              filterable=true
              none="admin.form_templates.translations.choose_language"
            }}
            @value={{this.sourceLocale}}
            @valueProperty="value"
          />
        </div>
      {{/if}}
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
          @type="textarea"
          as |field|
        >
          <field.Control placeholder={{this.outputPlaceholder}} />
        </form.Field>
      </Form>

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
