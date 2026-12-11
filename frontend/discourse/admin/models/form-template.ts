import { ajax } from "discourse/lib/ajax";
import RestModel from "discourse/models/rest";

/** `/admin/customize/form-templates` record; `template` is YAML text. */
export interface FormTemplateFields {
  id: number;
  name: string;
  template: string;
  /** Liquid that renders the post; blank uses the default layout. */
  output_template: string | null;
  locale?: string | null;
}

/** Form input; new templates have no id. */
export interface FormTemplateInput {
  id?: number;
  name: string;
  template: string;
  output_template?: string;
  locale?: string;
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
      data,
    });
  }

  static updateTemplate(
    id: number | string,
    data: FormTemplateInput
  ): Promise<{ form_template: FormTemplateFields }> {
    return ajax(`/admin/customize/form-templates/${id}.json`, {
      type: "PUT",
      data,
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

  /** Resolves the plain record, not a model instance. */
  static async findById(id: number | string): Promise<FormTemplateFields> {
    const result = await ajax<{ form_template: FormTemplateFields }>(
      `/admin/customize/form-templates/${id}.json`
    );
    return result.form_template;
  }

  /** Previews an unsaved template, so the echoed id can be null. */
  static validateTemplate(data: FormTemplateInput): Promise<{
    form_template: { id: number | null; name: string; template: string };
  }> {
    return ajax(`/admin/customize/form-templates/preview.json`, {
      type: "GET",
      data,
    });
  }
}
