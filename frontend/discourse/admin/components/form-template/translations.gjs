import Component from "@glimmer/component";
import { cached, tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { service } from "@ember/service";
import AdminConfigAreaCard from "discourse/admin/components/admin-config-area-card";
import FormTemplate from "discourse/admin/models/form-template";
import Form from "discourse/components/form";
import FormTemplateFormPreview from "discourse/components/modal/form-template-form-preview";
import PluginOutlet from "discourse/components/plugin-outlet";
import lazyHash from "discourse/helpers/lazy-hash";
import { ajax } from "discourse/lib/ajax";
import { popupAjaxError } from "discourse/lib/ajax-error";
import { sanitize } from "discourse/lib/text";
import ComboBox from "discourse/select-kit/components/combo-box";
import DConditionalLoadingSpinner from "discourse/ui-kit/d-conditional-loading-spinner";
import { i18n } from "discourse-i18n";

export default class FormTemplateTranslations extends Component {
  @service dialog;
  @service languageNameLookup;
  @service modal;
  @service siteSettings;
  @service toasts;

  @tracked data;
  @tracked confirmed = new Set();
  @tracked loading = false;
  @tracked saving = false;
  @tracked locale;
  @tracked statuses = {};

  formApi;
  #loadSequence = 0;

  constructor() {
    super(...arguments);
    if (
      this.siteSettings.content_localization_enabled &&
      this.args.model.locale
    ) {
      this.load();
    }
  }

  get endpoint() {
    return `/admin/customize/form-templates/${this.args.model.id}/translations.json`;
  }

  @cached
  get formData() {
    return Object.fromEntries(
      this.data.entries.map(({ key, translation }) => [key, translation ?? ""])
    );
  }

  get locales() {
    return this.siteSettings.available_locales
      .filter(
        ({ value }) =>
          value.toLowerCase().split(/[-_]/)[0] !==
          this.args.model.locale.toLowerCase().split(/[-_]/)[0]
      )
      .map(({ value }) => ({
        value,
        name: i18n("admin.form_templates.translations.locale_status", {
          language: this.languageNameLookup.getLanguageName(value),
          status: i18n(
            `admin.form_templates.translations.status.${this.statuses[value] ?? "missing"}`
          ),
        }),
      }));
  }

  @action
  registerFormApi(api) {
    this.formApi = api;
  }

  @action
  selectLocale(locale) {
    if (this.saving || locale === this.locale) {
      return;
    }
    if (this.formApi?.isDirty || this.confirmed.size) {
      this.dialog.yesNoConfirm({
        message: i18n("form_kit.dirty_form"),
        didConfirm: () => this.load(locale),
      });
    } else {
      this.load(locale);
    }
  }

  @action
  async load(locale) {
    const sequence = ++this.#loadSequence;
    this.formApi = null;
    this.locale = locale;
    this.data = null;
    this.confirmed = new Set();
    this.loading = true;
    try {
      const result = await ajax(this.endpoint, {
        data: locale ? { locale } : {},
      });
      if (!this.isDestroying && sequence === this.#loadSequence) {
        this.statuses = result.locales;
        this.data = locale ? result : null;
      }
    } catch (error) {
      if (!this.isDestroying && sequence === this.#loadSequence) {
        popupAjaxError(error);
      }
    } finally {
      if (!this.isDestroying && sequence === this.#loadSequence) {
        this.loading = false;
      }
    }
  }

  @action
  confirm(key) {
    this.confirmed = new Set([...this.confirmed, key]);
  }

  @action
  isConfirmed(key) {
    return this.confirmed.has(key);
  }

  @action
  entryTitle(entry) {
    const kind = i18n(`admin.form_templates.translations.fields.${entry.kind}`);
    return entry.field_id
      ? i18n("admin.form_templates.translations.field", {
          field: entry.field_id,
          kind,
        })
      : kind;
  }

  @action
  async save(values) {
    const locale = this.locale;
    const changes = this.data.entries
      .filter(
        ({ key, translation }) =>
          this.confirmed.has(key) || (values[key] ?? "") !== (translation ?? "")
      )
      .map(({ key, version }) => ({ key, version, text: values[key] ?? "" }));
    if (changes.length === 0) {
      return;
    }

    this.saving = true;
    try {
      const result = await ajax(this.endpoint, {
        type: "PUT",
        contentType: "application/json",
        data: JSON.stringify({ locale, revision: this.data.revision, changes }),
      });
      this.statuses = { ...this.statuses, [locale]: result.status };
      if (locale === this.locale) {
        this.data = result;
        this.confirmed = new Set();
      }
      this.toasts.success({ data: { message: i18n("saved") } });
    } catch (error) {
      popupAjaxError(error);
    } finally {
      this.saving = false;
    }
  }

  @action
  async preview(values) {
    const fields = this.data.entries
      .filter(({ key, translation, needs_review, kind }) => {
        return (
          kind !== "name" &&
          values[key]?.trim() &&
          (!needs_review ||
            this.confirmed.has(key) ||
            values[key] !== translation)
        );
      })
      .map((entry) => ({
        ...entry,
        translation:
          entry.kind === "description"
            ? sanitize(values[entry.key])
            : values[entry.key],
      }));
    try {
      const { id, name, template } = this.args.model;
      const { form_template } = await FormTemplate.validateTemplate({
        id,
        name,
        template,
      });
      this.modal.show(FormTemplateFormPreview, {
        model: {
          content: form_template.template,
          formTemplateId: id,
          translatedFields: fields,
          showPostPreview: true,
        },
      });
    } catch (error) {
      popupAjaxError(error);
    }
  }

  <template>
    {{#if this.siteSettings.content_localization_enabled}}
      <AdminConfigAreaCard @heading="admin.form_templates.translations.title">
        <:content>
          {{#if @model.locale}}
            <label for="form-template-translation-locale">
              {{i18n "admin.form_templates.translations.target_language"}}
            </label>
            <ComboBox
              @content={{this.locales}}
              @id="form-template-translation-locale"
              @onChange={{this.selectLocale}}
              @options={{hash
                disabled=this.saving
                filterable=true
                none="admin.form_templates.translations.choose_language"
              }}
              @value={{this.locale}}
              @valueProperty="value"
            />
            <DConditionalLoadingSpinner @condition={{this.loading}}>
              {{#if this.data}}
                <Form
                  @commitOnSubmit={{false}}
                  @data={{this.formData}}
                  @onRegisterApi={{this.registerFormApi}}
                  @onSubmit={{this.save}}
                  as |form values|
                >
                  {{#each this.data.entries as |entry|}}
                    <p dir="auto">{{entry.source}}</p>
                    {{#if entry.needs_review}}
                      <p>{{i18n
                          "admin.form_templates.translations.status.needs_review"
                        }}</p>
                      <form.Button
                        @action={{fn this.confirm entry.key}}
                        @disabled={{or
                          this.saving
                          (this.isConfirmed entry.key)
                        }}
                        @label="admin.form_templates.translations.confirm"
                      />
                    {{/if}}
                    <form.Field
                      @disabled={{this.saving}}
                      @name={{entry.key}}
                      @title={{this.entryTitle entry}}
                      @type="textarea"
                      as |field|
                    >
                      <field.Control dir="auto" />
                    </form.Field>
                  {{/each}}
                  <form.Button
                    @action={{fn this.preview values}}
                    @disabled={{this.saving}}
                    @label="admin.form_templates.translations.preview"
                  />
                  <PluginOutlet
                    @name="form-template-translation-actions"
                    @outletArgs={{lazyHash
                      formTemplateId=@model.id
                      locale=this.locale
                      revision=this.data.revision
                      translationData=this.data
                      saving=this.saving
                      values=values
                      setValues=form.setProperties
                    }}
                  />
                  <form.Submit />
                </Form>
              {{/if}}
            </DConditionalLoadingSpinner>
          {{else}}
            <p>{{i18n
                "admin.form_templates.translations.set_source_language"
              }}</p>
          {{/if}}
        </:content>
      </AdminConfigAreaCard>
    {{/if}}
  </template>
}
