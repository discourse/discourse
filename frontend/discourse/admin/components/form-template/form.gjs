import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action, set } from "@ember/object";
import { service } from "@ember/service";
import FormTemplateValidationOptionsModal from "discourse/admin/components/modal/form-template-validation-options";
import { transitionToAdminPage } from "discourse/admin/lib/admin-detail-routes";
import { templateFormFields } from "discourse/admin/lib/template-form-fields";
import FormTemplate from "discourse/admin/models/form-template";
import CodeEditor from "discourse/components/code-editor";
import Form from "discourse/components/form";
import FormTemplateFormPreview from "discourse/components/modal/form-template-form-preview";
import { popupAjaxError } from "discourse/lib/ajax-error";
import DButton from "discourse/ui-kit/d-button";
import DTextField from "discourse/ui-kit/d-text-field";
import { i18n } from "discourse-i18n";

const OUTPUT_ANSWER_EXAMPLE = "{{ answers.name }}";

export default class FormTemplateForm extends Component {
  @service router;
  @service dialog;
  @service languageNameLookup;
  @service modal;
  @service siteSettings;
  @service toasts;

  @tracked formSubmitted = false;
  @tracked templateContent = this.args.model?.template || "";
  @tracked processedTemplateContent = "";
  @tracked templateName = this.args.model?.name || "";

  @tracked showFormTemplateFormPreview;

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
  #outputForm = null;
  #leaving = false;
  #savedName = this.args.model?.name || "";
  #savedTemplate = this.args.model?.template || "";
  #savedOutput = this.args.model?.output_template || "";

  #confirmLeave = (transition) => {
    const routeChanging = transition.to?.name !== transition.from?.name;
    if (
      this.#leaving ||
      transition.isAborted ||
      (transition.queryParamsOnly && !routeChanging) ||
      !this.#hasUnsavedChanges
    ) {
      return;
    }

    transition.abort();
    this.dialog.yesNoConfirm({
      message: i18n("form_kit.dirty_form"),
      didConfirm: () => {
        this.#leaving = true;
        transition.retry();
      },
    });
  };

  constructor() {
    super(...arguments);
    this.router.on("routeWillChange", this.#confirmLeave);
  }

  willDestroy() {
    super.willDestroy(...arguments);
    this.router.off("routeWillChange", this.#confirmLeave);
  }

  get outputAnswerExample() {
    return OUTPUT_ANSWER_EXAMPLE;
  }

  get outputPlaceholder() {
    return `## ${OUTPUT_ANSWER_EXAMPLE}`;
  }

  get disablePreviewButton() {
    return Boolean(!this.templateName.length || !this.templateContent.length);
  }

  /** A new template must not change before it exists, or the next save creates it again. */
  get isCreating() {
    return this.formSubmitted && !this.isEditing;
  }

  get disableSubmitButton() {
    return (
      Boolean(!this.templateName.length || !this.templateContent.length) ||
      this.formSubmitted
    );
  }

  get #hasUnsavedChanges() {
    return (
      this.templateName !== this.#savedName ||
      this.templateContent !== this.#savedTemplate ||
      (this.#outputForm?.get("outputTemplate") || "") !== this.#savedOutput
    );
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

    this.#save(postData);
  }

  /** The leave check below covers the output template too, so FormKit skips its own. */
  @action
  skipOutputDirtyCheck() {
    return false;
  }

  @action
  onCancel() {
    this.#leaving = true;
    this.#toList();
  }

  @action
  onDelete() {
    return this.dialog.deleteConfirm({
      title: i18n("admin.form_templates.delete_confirm"),
      didConfirm: () => {
        FormTemplate.deleteTemplate(this.args.model.id)
          .then(() => {
            this.#leaving = true;
            this.#toList();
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

  #toList() {
    transitionToAdminPage(
      this.router,
      this.siteSettings,
      "adminCustomizeFormTemplates.index"
    );
  }

  #save(postData) {
    this.formSubmitted = true;
    FormTemplate.createOrUpdateTemplate(postData)
      .then(({ form_template }) => {
        this.formSubmitted = false;
        this.#savedName = postData.name;
        this.#savedTemplate = postData.template;
        this.#savedOutput = postData.output_template;
        this.toasts.success({ data: { message: i18n("saved") } });

        if (this.isEditing) {
          set(this.args.model, "name", postData.name);
        } else {
          this.#leaving = true;
          transitionToAdminPage(
            this.router,
            this.siteSettings,
            "adminCustomizeFormTemplates.edit",
            form_template.id
          );
        }
      })
      .catch((e) => {
        this.formSubmitted = false;
        const removals =
          e.jqXHR?.status === 409 && e.jqXHR.responseJSON?.translation_removals;
        if (removals) {
          this.#confirmTranslationRemoval(postData, removals);
        } else {
          popupAjaxError(e);
        }
      });
  }

  #confirmTranslationRemoval(postData, removals) {
    const count = Object.values(removals).reduce((sum, n) => sum + n, 0);
    const languages = Object.keys(removals)
      .map((locale) => this.languageNameLookup.getLanguageName(locale))
      .join(", ");

    this.dialog.yesNoConfirm({
      message: i18n("admin.form_templates.translation_removal_confirm", {
        count,
        languages,
      }),
      didConfirm: () =>
        this.#save({ ...postData, confirm_translation_removal: true }),
    });
  }

  <template>
    <div class="form-templates__form">
      <div class="control-group">
        <label for="template-name">
          {{i18n "admin.form_templates.new_template_form.name.label"}}
        </label>
        <DTextField
          class="form-templates__form-name-input"
          @disabled={{this.isCreating}}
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
              @disabled={{this.isCreating}}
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
          @disabled={{this.isCreating}}
          @language="yaml"
          @onChange={{fn (mut this.templateContent)}}
          @value={{this.templateContent}}
        />
      </div>

      <Form
        @data={{this.outputData}}
        @onDirtyCheck={{this.skipOutputDirtyCheck}}
        @onRegisterApi={{this.registerOutputForm}}
        as |form|
      >
        <form.Field
          @description={{i18n
            "admin.form_templates.new_template_form.output.description"
            example=this.outputAnswerExample
          }}
          @disabled={{this.isCreating}}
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
