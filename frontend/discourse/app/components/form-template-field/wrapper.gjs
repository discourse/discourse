import Component from "@glimmer/component";
import { cached, tracked } from "@glimmer/tracking";
import { action, get } from "@ember/object";
import didUpdate from "@ember/render-modifiers/modifiers/did-update";
import { next } from "@ember/runloop";
import { service } from "@ember/service";
import { waitForPromise } from "@ember/test-waiters";
import FormTemplate from "discourse/models/form-template";
import CheckboxField from "./checkbox.gjs";
import ComposerField from "./composer.gjs";
import DropdownField from "./dropdown.gjs";
import InputField from "./input.gjs";
import MultiSelectField from "./multi-select.gjs";
import TagChooserField from "./tag-chooser.gjs";
import TextareaField from "./textarea.gjs";
import UploadField from "./upload.gjs";

const FormTemplateField = <template>
  <@component
    @attributes={{@content.attributes}}
    @choiceLabels={{@content.choiceLabels}}
    @choices={{@content.choices}}
    @id={{@content.id}}
    @onChange={{@onChange}}
    @preview={{@preview}}
    @uppyComposerUpload={{@uppyComposerUpload}}
    @validations={{@content.validations}}
    @value={{@initialValue}}
  />
</template>;

export default class FormTemplateFieldWrapper extends Component {
  @service composer;
  @service siteSettings;

  /** @type {unknown} */
  @tracked error = null;

  /** @type {unknown} */
  @tracked parsedTemplate = null;

  @tracked initialValues = this.args.initialValues ?? {};
  @tracked loadedTemplateId;
  @tracked translatedFields;

  fieldTypes = {
    checkbox: CheckboxField,
    input: InputField,
    dropdown: DropdownField,
    "multi-select": MultiSelectField,
    textarea: TextareaField,
    "tag-chooser": TagChooserField,
    upload: UploadField,
    composer: ComposerField,
  };

  #templateLoadSequence = 0;

  constructor() {
    super(...arguments);

    if (this.args.content) {
      // Content used when no id exists yet
      // (i.e. previewing while creating a new template)
      this.#loadTemplate(this.args.content);
    } else if (this.args.id) {
      this.#fetchTemplate(this.args.id);
    }

    if (!this.args.preview) {
      next(this, () => {
        this.composer.set(
          "allowPreview",
          this.siteSettings.show_preview_for_form_templates
        );
      });
    }
  }

  // child components expect an onChange function
  get onChange() {
    return this.args.onChange || (() => {});
  }

  @cached
  get displayTemplate() {
    const fields = this.args.translatedFields ?? this.translatedFields;
    if (!fields?.length) {
      return this.parsedTemplate;
    }

    const byId = new Map();
    for (const entry of fields) {
      const entries = byId.get(entry.field_id) ?? [];
      entries.push(entry);
      byId.set(entry.field_id, entries);
    }
    return this.parsedTemplate.map((field) => {
      const entries = byId.get(String(field.id));
      if (!entries) {
        return field;
      }

      const attributes = { ...field.attributes };
      const choiceLabels = new Map();
      for (const { kind, source, translation } of entries) {
        if (kind === "choice") {
          choiceLabels.set(source, translation);
        } else {
          attributes[kind] = translation;
        }
      }
      return { ...field, attributes, choiceLabels };
    });
  }

  @action
  initialValue(fieldId) {
    return Object.hasOwn(this.initialValues, fieldId)
      ? this.initialValues[fieldId]
      : undefined;
  }

  @action
  refreshTemplate() {
    if (this.args.id === this.loadedTemplateId && this.parsedTemplate) {
      return;
    }
    this.parsedTemplate = null;
    this.loadedTemplateId = undefined;
    if (Array.isArray(this.args?.id) && this.args?.id.length === 0) {
      return;
    }

    return this.#fetchTemplate(this.args.id);
  }

  async #fetchTemplate(id) {
    const sequence = ++this.#templateLoadSequence;
    const response = await FormTemplate.findById(id);
    const { template, translated_fields } = response.form_template;
    return this.#loadTemplate(template, id, sequence, translated_fields);
  }

  async #loadTemplate(
    templateContent,
    id = this.args.id,
    sequence = ++this.#templateLoadSequence,
    translatedFields
  ) {
    try {
      const promise = import("js-yaml");
      waitForPromise(promise);
      const { load } = await promise;
      if (
        sequence !== this.#templateLoadSequence ||
        id !== this.args.id ||
        this.isDestroying
      ) {
        return;
      }
      this.parsedTemplate = load(templateContent);
      this.translatedFields = translatedFields;
      this.loadedTemplateId = id;
      this.args.onSelectFormTemplate?.(this.parsedTemplate, id);
      this.initialValues = this.args.initialValues ?? {};
    } catch (e) {
      this.error = e;
    }
  }

  <template>
    <div
      class="form-template-form__wrapper"
      data-form-template-id={{this.loadedTemplateId}}
      {{didUpdate this.refreshTemplate @id}}
    >
      {{#if this.parsedTemplate}}
        {{#each this.displayTemplate as |content|}}
          <FormTemplateField
            @component={{get this.fieldTypes content.type}}
            @content={{content}}
            @initialValue={{this.initialValue content.id}}
            @onChange={{this.onChange}}
            @preview={{@preview}}
            @uppyComposerUpload={{@uppyComposerUpload}}
          />
        {{/each}}
      {{else if this.error}}
        <div class="alert alert-error">
          {{this.error}}
        </div>
      {{/if}}
    </div>
  </template>
}
