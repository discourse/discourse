import Component from "@glimmer/component";
import { cached, tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { service } from "@ember/service";
import FormTemplate from "discourse/admin/models/form-template";
import Form from "discourse/components/form";
import FormTemplateFormPreview from "discourse/components/modal/form-template-form-preview";
import { popupAjaxError } from "discourse/lib/ajax-error";
import { eq } from "discourse/truth-helpers/index";
import DButton from "discourse/ui-kit/d-button";
import DNativeSelect from "discourse/ui-kit/d-native-select";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import DSelectLocale from "discourse/ui-kit/select/recipes/locales/d-select-locale";
import { selectOption } from "discourse/ui-kit/select/select-engine";
import { i18n } from "discourse-i18n";

function baseLocale(locale) {
  return (locale ?? "").toLowerCase().split(/[-_]/)[0];
}

function sameItem(a, b) {
  return (
    a.field_id === b.field_id &&
    a.attribute === b.attribute &&
    a.choice === b.choice
  );
}

export default class FormTemplateTranslations extends Component {
  @service dialog;
  @service languageNameLookup;
  @service siteSettings;
  @service toasts;

  @tracked savedData = null;
  @tracked locale = this.args.model.localizations[0]?.locale ?? null;
  @tracked
  sourceLocale = this.args.model.locale ?? this.siteSettings.default_locale;
  @tracked previewContent = null;
  @tracked previewTranslations = null;
  @tracked reviewed = new Set();
  @tracked formVersion = 0;
  @tracked localeSelectVersion = 0;

  #formApi = null;

  /** The saved state, refreshed by each save or delete. */
  get data() {
    return this.savedData ?? this.args.model;
  }

  get sourceLocaleOptions() {
    return this.siteSettings.available_locales;
  }

  get localeOptions() {
    return this.#targetLocaleCodes().map((locale) => ({
      value: locale,
      name: this.#localeLabel(locale),
    }));
  }

  /** The translation languages for the new select, each with its progress below its name. */
  get targetLocales() {
    return this.#targetLocaleCodes().map((locale) =>
      selectOption(this.#localeRecord(locale), {
        description: this.#localeProgress(locale),
      })
    );
  }

  get hasSavedTranslation() {
    return this.data.localizations.some(({ locale }) => locale === this.locale);
  }

  /** Keyed by locale and save count, so the form rebuilds with saved values. */
  get formKeys() {
    return this.locale ? [`${this.locale}-${this.formVersion}`] : [];
  }

  /** Rebuilds the language selects so a cancelled change shows the current languages. */
  get localeSelectKeys() {
    return [this.localeSelectVersion];
  }

  @cached
  get rows() {
    const entries = this.#entriesFor(this.locale);
    return this.data.items.map((item, index) => {
      const entry = entries.find((saved) => sameItem(saved, item));
      return {
        item,
        entry,
        name: `item_${index}`,
        outdated: Boolean(entry && entry.source !== item.source),
      };
    });
  }

  get groups() {
    const groups = [];
    for (const row of this.rows) {
      const key = row.item.field_id ?? "";
      let group = groups.at(-1);
      if (!group || group.key !== key) {
        group = {
          key,
          title:
            row.item.field_id === null
              ? i18n("admin.form_templates.translations.name_section")
              : row.item.field_label,
          rows: [],
        };
        groups.push(group);
      }
      group.rows.push(row);
    }
    return groups;
  }

  @cached
  get formData() {
    return Object.fromEntries(
      this.rows.map(({ name, entry }) => [name, entry?.text ?? ""])
    );
  }

  get targetLang() {
    return this.locale?.replace("_", "-");
  }

  @action
  registerFormApi(api) {
    this.#formApi = api;
  }

  @action
  changeSourceLocale(locale) {
    if (baseLocale(locale) !== baseLocale(this.locale)) {
      this.sourceLocale = locale;
    } else if (this.#formApi?.isDirty || this.reviewed.size) {
      this.dialog.yesNoConfirm({
        message: i18n("form_kit.dirty_form"),
        didConfirm: () => {
          this.sourceLocale = locale;
          this.#switchLocale(null);
        },
        didCancel: () => this.localeSelectVersion++,
      });
    } else {
      this.sourceLocale = locale;
      this.#switchLocale(null);
    }
  }

  @action
  changeLocale(locale) {
    if (this.#formApi?.isDirty || this.reviewed.size) {
      this.dialog.yesNoConfirm({
        message: i18n("form_kit.dirty_form"),
        didConfirm: () => this.#switchLocale(locale),
        didCancel: () => this.localeSelectVersion++,
      });
    } else {
      this.#switchLocale(locale);
    }
  }

  @action
  kindLabel(item) {
    if (item.attribute !== "name") {
      return i18n(`admin.form_templates.translations.kinds.${item.attribute}`);
    }
  }

  @action
  reviewNote(row) {
    if (!row.outdated || this.reviewed.has(row.name)) {
      return;
    }
    return i18n("admin.form_templates.translations.original_changed", {
      previous: row.entry.source,
    });
  }

  @action
  keepTranslation(row) {
    this.reviewed = new Set([...this.reviewed, row.name]);
  }

  @action
  async save(values) {
    const changes = this.rows
      .filter(
        ({ name, entry }) =>
          (values[name] ?? "").trim() !== (entry?.text ?? "") ||
          this.reviewed.has(name)
      )
      .map(({ name, item }) => ({
        field_id: item.field_id,
        attribute: item.attribute,
        choice: item.choice,
        text: values[name] ?? "",
        source: item.source,
      }));

    if (!changes.length && this.sourceLocale === this.data.locale) {
      return;
    }

    try {
      this.#update(
        await FormTemplate.saveTranslation(this.data.id, this.locale, {
          source_locale: this.sourceLocale,
          changes,
        })
      );
      this.toasts.success({
        data: { message: i18n("admin.form_templates.translations.saved") },
      });
    } catch (error) {
      popupAjaxError(error);
    }
  }

  @action
  deleteTranslation() {
    this.dialog.deleteConfirm({
      title: i18n("admin.form_templates.translations.delete_confirm", {
        language: this.languageNameLookup.getLanguageName(this.locale),
      }),
      didConfirm: async () => {
        try {
          this.#update(
            await FormTemplate.deleteTranslation(this.data.id, this.locale)
          );
        } catch (error) {
          popupAjaxError(error);
        }
      },
    });
  }

  @action
  async preview(values) {
    try {
      const { form_template } = await FormTemplate.validateTemplate({
        id: this.data.id,
      });
      this.previewTranslations = this.#overlay(values);
      this.previewContent = form_template.template;
    } catch (error) {
      popupAjaxError(error);
    }
  }

  @action
  closePreview() {
    this.previewContent = null;
    this.previewTranslations = null;
  }

  #switchLocale(locale) {
    this.locale = locale;
    this.reviewed = new Set();
    this.#formApi = null;
  }

  #update(data) {
    this.savedData = data;
    this.reviewed = new Set();
    this.formVersion++;
    this.#formApi = null;
  }

  #entriesFor(locale) {
    return (
      this.data.localizations.find((localization) => {
        return localization.locale === locale;
      })?.entries ?? []
    );
  }

  #targetLocaleCodes() {
    const locales = new Set(
      this.siteSettings.available_content_localization_locales.map(
        ({ value }) => value
      )
    );
    this.data.localizations.forEach(({ locale }) => locales.add(locale));

    return [...locales].filter(
      (locale) => baseLocale(locale) !== baseLocale(this.sourceLocale)
    );
  }

  #localeCounts(locale) {
    const entries = this.#entriesFor(locale);
    const outdated = entries.filter((entry) => {
      const item = this.data.items.find((i) => sameItem(i, entry));
      return item && item.source !== entry.source;
    }).length;

    return { translated: entries.length, outdated };
  }

  #localeLabel(locale) {
    const language = this.languageNameLookup.getLanguageName(locale);
    const { translated, outdated } = this.#localeCounts(locale);

    if (outdated) {
      return i18n("admin.form_templates.translations.locale_needs_review", {
        language,
        count: outdated,
      });
    }

    return i18n("admin.form_templates.translations.locale_progress", {
      language,
      translated,
      total: this.data.items.length,
    });
  }

  #localeProgress(locale) {
    const { translated, outdated } = this.#localeCounts(locale);

    if (outdated) {
      return i18n("admin.form_templates.translations.needs_review", {
        count: outdated,
      });
    }

    return i18n("admin.form_templates.translations.progress", {
      translated,
      total: this.data.items.length,
    });
  }

  /** The site's record for a locale, or one named by its code when the site doesn't list it. */
  #localeRecord(locale) {
    const record = this.siteSettings.available_locales.find(
      ({ value }) => value === locale
    );
    if (record) {
      return record;
    }

    const name = this.languageNameLookup.getLanguageName(locale);
    return { value: locale, name, native_name: name, localized_name: name };
  }

  /** Builds the composer overlay from unsaved values, like the server does. */
  #overlay(values) {
    const overlay = {};
    for (const { name, item, entry, outdated } of this.rows) {
      const text = (values[name] ?? "").trim();
      const changed = text !== (entry?.text ?? "");
      if (
        !text ||
        item.field_id === null ||
        (outdated && !changed && !this.reviewed.has(name))
      ) {
        continue;
      }

      const field = (overlay[item.field_id] ??= {});
      if (item.attribute === "choice") {
        (field.choices ??= {})[item.choice] = text;
      } else {
        field[item.attribute] = text;
      }
    }
    return overlay;
  }

  <template>
    <div class="form-template-translations">
      <p class="form-template-translations__description">
        {{i18n "admin.form_templates.translations.description"}}
      </p>

      <div class="form-template-translations__languages">
        <div class="form-template-translations__language">
          <label for="form-template-source-locale">
            {{i18n "admin.form_templates.translations.source_language"}}
          </label>
          {{#each this.localeSelectKeys key="@identity"}}
            {{! TODO (select-kit-replacement-cleanup): Remove the legacy branch after rollout. }}
            {{#if this.siteSettings.enable_new_select_controls}}
              <DSelectLocale
                class="form-template-translations__source-locale"
                @clearMode="never"
                @id="form-template-source-locale"
                @onChange={{this.changeSourceLocale}}
                @value={{this.sourceLocale}}
              />
            {{else}}
              <DNativeSelect
                id="form-template-source-locale"
                @onChange={{this.changeSourceLocale}}
                @value={{this.sourceLocale}}
                as |select|
              >
                {{#each this.sourceLocaleOptions as |option|}}
                  <select.Option @value={{option.value}}>
                    {{option.name}}
                  </select.Option>
                {{/each}}
              </DNativeSelect>
            {{/if}}
          {{/each}}
        </div>

        <div class="form-template-translations__language">
          <label for="form-template-target-locale">
            {{i18n "admin.form_templates.translations.language"}}
          </label>
          {{#each this.localeSelectKeys key="@identity"}}
            {{! TODO (select-kit-replacement-cleanup): Remove the legacy branch after rollout. }}
            {{#if this.siteSettings.enable_new_select_controls}}
              <DSelectLocale
                class="form-template-translations__target-locale"
                @clearMode="never"
                @contentClass="form-template-translations__locale-list"
                @id="form-template-target-locale"
                @locales={{this.targetLocales}}
                @onChange={{this.changeLocale}}
                @texts={{hash
                  placeholder=(i18n
                    "admin.form_templates.translations.choose_language"
                  )
                }}
                @value={{this.locale}}
              />
            {{else}}
              <DNativeSelect
                id="form-template-target-locale"
                @includeNone={{true}}
                @nonePlaceholder={{i18n
                  "admin.form_templates.translations.choose_language"
                }}
                @onChange={{this.changeLocale}}
                @value={{this.locale}}
                as |select|
              >
                {{#each this.localeOptions as |option|}}
                  <select.Option @value={{option.value}}>
                    {{option.name}}
                  </select.Option>
                {{/each}}
              </DNativeSelect>
            {{/if}}
          {{/each}}
        </div>
      </div>

      {{#each this.formKeys key="@identity"}}
        <Form
          class="form-template-translations__form"
          @data={{this.formData}}
          @onRegisterApi={{this.registerFormApi}}
          @onSubmit={{this.save}}
          as |form values|
        >
          <p class="form-template-translations__hint">
            {{i18n "admin.form_templates.translations.hint"}}
          </p>

          {{#each this.groups as |group|}}
            <form.Section
              class="form-template-translations__group"
              @title={{group.title}}
            >
              {{#each group.rows as |row|}}
                <form.Field
                  @format="full"
                  @helpText={{this.kindLabel row.item}}
                  @name={{row.name}}
                  @showOptional={{false}}
                  @title={{row.item.source}}
                  @type={{if
                    (eq row.item.attribute "description")
                    "textarea"
                    "input"
                  }}
                  as |field|
                >
                  <field.Control dir="auto" lang={{this.targetLang}} />
                </form.Field>
                {{#let (this.reviewNote row) as |note|}}
                  {{#if note}}
                    <div class="form-template-translations__review">
                      {{dIcon "triangle-exclamation"}}
                      <span>{{note}}</span>
                      <DButton
                        class="btn-default btn-small"
                        @action={{fn this.keepTranslation row}}
                        @label="admin.form_templates.translations.keep"
                      />
                    </div>
                  {{/if}}
                {{/let}}
              {{/each}}
            </form.Section>
          {{/each}}

          <form.Actions>
            <form.Submit @label="admin.form_templates.translations.save" />
            <form.Button
              class="btn-default form-template-translations__preview"
              @action={{fn this.preview values}}
              @icon="eye"
              @label="admin.form_templates.translations.preview"
            />
            {{#if this.hasSavedTranslation}}
              <form.Button
                class="btn-danger"
                @action={{this.deleteTranslation}}
                @icon="trash-can"
                @label="admin.form_templates.translations.delete"
              />
            {{/if}}
          </form.Actions>
        </Form>
      {{/each}}
    </div>

    {{#if this.previewContent}}
      <FormTemplateFormPreview
        @closeModal={{this.closePreview}}
        @content={{this.previewContent}}
        @translations={{this.previewTranslations}}
      />
    {{/if}}
  </template>
}
