import { ajax } from "discourse/lib/ajax";
import RestModel from "discourse/models/rest";

/** Display-only copy for fields, keyed by their source IDs. */
export type FormTemplateTranslations = Record<
  string,
  {
    label?: string;
    description?: string;
    placeholder?: string;
    none_label?: string;
    /** Display labels keyed by the source option values. */
    choices?: Record<string, string>;
  }
>;

/** Plain JSON returned by the form-template endpoints, rather than a model instance. */
export interface FormTemplatePayload {
  id: number;
  name: string;
  template: string;
}

interface FormTemplateDetailPayload extends FormTemplatePayload {
  /** Present when localized copy is available. */
  field_translations?: FormTemplateTranslations;
}

export default class FormTemplate extends RestModel {
  static async findAll(): Promise<FormTemplatePayload[]> {
    const result = await ajax<{
      form_templates: FormTemplatePayload[];
    }>("/form-templates.json");
    return result.form_templates;
  }

  /** Returns the entire show envelope, unlike the index factory's array. */
  static async findById(
    id: number
  ): Promise<{ form_template: FormTemplateDetailPayload }> {
    return await ajax(`/form-templates/${id}.json`);
  }
}
