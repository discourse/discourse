import { ajax } from "discourse/lib/ajax";
import RestModel from "discourse/models/rest";

/** Identifies one translatable text: the name, a field text, or a choice. */
export interface FormTemplateTranslationKey {
  /** Null for the form template name. */
  field_id: string | null;
  attribute:
    | "name"
    | "label"
    | "description"
    | "placeholder"
    | "none_label"
    | "choice";
  choice: string | null;
}

/** A text of the source template that can be translated. */
export interface FormTemplateTranslationItem extends FormTemplateTranslationKey {
  source: string;

  /** Source label of the field, or its id when it has no label. */
  field_label: string | null;
}

/** A saved translation and the source text it was translated from. */
export interface FormTemplateTranslationEntry extends FormTemplateTranslationKey {
  text: string;
  source: string;
}

/** Everything the translations page edits, for all languages. */
export interface FormTemplateTranslationSet {
  id: number;
  name: string;

  /** Original language of the template; null until an admin sets it. */
  locale: string | null;
  items: FormTemplateTranslationItem[];
  localizations: {
    locale: string;
    entries: FormTemplateTranslationEntry[];
  }[];
}

/** A changed text; a blank text removes the translation. */
export interface FormTemplateTranslationChange extends FormTemplateTranslationKey {
  text: string;
  source: string;
}

/** `/admin/customize/form-templates` record; `template` is YAML text. */
export interface FormTemplateFields {
  id: number;
  name: string;
  locale: string | null;
  template: string;

  /** Liquid that renders the post; blank uses the default layout. */
  output_template: string | null;
}

/** Form input; new templates have no id. */
export interface FormTemplateInput {
  id?: number;
  name: string;
  template: string;
  output_template?: string;

  /** Saves even when the change removes saved translations. */
  confirm_translation_removal?: boolean;
}

// eslint-disable-next-line @typescript-eslint/no-empty-object-type, @typescript-eslint/no-unsafe-declaration-merging
export default interface FormTemplate extends FormTemplateFields {}

// eslint-disable-next-line @typescript-eslint/no-unsafe-declaration-merging
export default class FormTemplate extends RestModel {
  static createTemplate(
    data: FormTemplateInput
  ): Promise<{ form_template: FormTemplateFields }> {
    return ajax("/admin/customize/form-templates.json", {
      type: "POST",
      contentType: "application/json",
      data: JSON.stringify(data),
    });
  }

  static updateTemplate(
    id: number | string,
    data: FormTemplateInput
  ): Promise<{ form_template: FormTemplateFields }> {
    return ajax(`/admin/customize/form-templates/${id}.json`, {
      type: "PUT",
      contentType: "application/json",
      data: JSON.stringify(data),
    });
  }

  static createOrUpdateTemplate(
    data: FormTemplateInput
  ): Promise<{ form_template: FormTemplateFields }> {
    if (data.id) {
      return this.updateTemplate(data.id, data);
    } else {
      return this.createTemplate(data);
    }
  }

  static deleteTemplate(id: number | string): Promise<{ success: string }> {
    return ajax(`/admin/customize/form-templates/${id}.json`, {
      type: "DELETE",
    });
  }

  /** Resolves the plain records, not model instances. */
  static async findAll(): Promise<FormTemplateFields[]> {
    const result = await ajax<{
      form_templates: FormTemplateFields[];
    }>("/admin/customize/form-templates.json");
    return result.form_templates;
  }

  static async findTranslations(
    id: number | string
  ): Promise<FormTemplateTranslationSet> {
    const result = await ajax<{ form_template: FormTemplateTranslationSet }>(
      `/admin/customize/form-templates/${id}/translations.json`
    );
    return result.form_template;
  }

  /** Saves the original language and the changed texts of one language. */
  static async saveTranslation(
    id: number | string,
    locale: string,
    data: { source_locale: string; changes: FormTemplateTranslationChange[] }
  ): Promise<FormTemplateTranslationSet> {
    const result = await ajax<{ form_template: FormTemplateTranslationSet }>(
      `/admin/customize/form-templates/${id}/translations/${locale}.json`,
      {
        type: "PUT",
        contentType: "application/json",
        data: JSON.stringify(data),
      }
    );
    return result.form_template;
  }

  static async deleteTranslation(
    id: number | string,
    locale: string
  ): Promise<FormTemplateTranslationSet> {
    const result = await ajax<{ form_template: FormTemplateTranslationSet }>(
      `/admin/customize/form-templates/${id}/translations/${locale}.json`,
      { type: "DELETE" }
    );
    return result.form_template;
  }

  /** Resolves the plain record, not a model instance. */
  static async findById(id: number | string): Promise<FormTemplateFields> {
    const result = await ajax<{ form_template: FormTemplateFields }>(
      `/admin/customize/form-templates/${id}.json`
    );
    return result.form_template;
  }

  /**
   * Previews an unsaved template, so the echoed id can be null. With only an
   * id, it previews the saved template.
   */
  static validateTemplate(
    data:
      | { id: number }
      | Pick<FormTemplateInput, "id" | "name" | "template" | "output_template">
  ): Promise<{
    form_template: { id: number | null; name: string; template: string };
  }> {
    return ajax(`/admin/customize/form-templates/preview.json`, {
      type: "GET",
      data,
    });
  }
}
