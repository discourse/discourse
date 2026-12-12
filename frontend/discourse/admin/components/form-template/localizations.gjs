import Component from "@glimmer/component";
import { get } from "@ember/helper";
import { action } from "@ember/object";
import { service } from "@ember/service";
import DButton from "discourse/ui-kit/d-button";
import DExpandingTextArea from "discourse/ui-kit/d-expanding-text-area";
import DFlashMessage from "discourse/ui-kit/d-flash-message";
import DNativeSelect from "discourse/ui-kit/d-native-select";
import DPageSubheader from "discourse/ui-kit/d-page-subheader";
import { i18n } from "discourse-i18n";

const EXAMPLE = JSON.stringify(
  { priority: { label: "Priorité", choices: { High: "Élevée" } } },
  null,
  2
);

export function baseLocale(locale) {
  return (locale ?? "").toLowerCase().split(/[-_]/)[0];
}

export default class FormTemplateLocalizations extends Component {
  @service languageNameLookup;
  @service siteSettings;

  example = EXAMPLE;

  targetLocales = (row) => {
    const supported =
      this.siteSettings.available_content_localization_locales.map(
        ({ value }) => value
      );
    const source = baseLocale(this.args.sourceLocale);

    return [...new Set([...supported, row.locale, row.original?.locale])]
      .filter(
        (value) =>
          value && (value === row.locale || baseLocale(value) !== source)
      )
      .map((value) => ({
        name: this.languageNameLookup.getLanguageName(value),
        value,
      }));
  };

  get sourceLocales() {
    const locales = this.siteSettings.available_locales;
    const original = this.args.originalSourceLocale;
    if (original && !locales.some(({ value }) => value === original)) {
      return [...locales, { name: original, value: original }];
    }
    return locales;
  }

  @action
  updateTranslations(key, event) {
    this.args.onChange(key, "text", event.target.value);
  }

  <template>
    <div class="control-group form-templates__localizations">
      <div class="control-group">
        <label for="form-template-source-locale">
          {{i18n "admin.form_templates.localizations.source_language"}}
        </label>
        <DNativeSelect
          aria-describedby="form-template-source-locale-description"
          id="form-template-source-locale"
          @includeNone={{not @originalSourceLocale}}
          @nonePlaceholder={{i18n
            "admin.form_templates.localizations.unknown_source_language"
          }}
          @onChange={{@onSourceLocaleChange}}
          @value={{@sourceLocale}}
          as |select|
        >
          {{#each this.sourceLocales as |locale|}}
            <select.Option
              @value={{locale.value}}
            >{{locale.name}}</select.Option>
          {{/each}}
        </DNativeSelect>
        <p class="desc" id="form-template-source-locale-description">
          {{i18n
            "admin.form_templates.localizations.source_language_description"
          }}
        </p>
      </div>

      <DPageSubheader
        @descriptionLabel={{i18n
          "admin.form_templates.localizations.description"
        }}
        @titleHeadingLevel={{3}}
        @titleLabel={{i18n "admin.form_templates.localizations.title"}}
      />

      {{#if @localizations.length}}
        <div id="form-template-localization-example">
          <p>{{i18n "admin.form_templates.localizations.example"}}</p>
          <pre><code>{{this.example}}</code></pre>
        </div>
      {{/if}}

      {{#each @localizations key="key" as |row|}}
        {{#let (get @errors row.key) as |error|}}
          <div class="form-templates__localization-row">
            <div class="form-templates__localization-controls">
              <label for="form-template-localization-locale-{{row.key}}">
                {{i18n "admin.form_templates.localizations.language"}}
              </label>
              <DNativeSelect
                class="form-templates__localization-locale"
                id="form-template-localization-locale-{{row.key}}"
                @onChange={{fn @onChange row.key "locale"}}
                @value={{row.locale}}
                as |select|
              >
                {{#each (this.targetLocales row) as |locale|}}
                  <select.Option
                    @value={{locale.value}}
                  >{{locale.name}}</select.Option>
                {{/each}}
              </DNativeSelect>
              <DButton
                class="btn-danger form-templates__localization-remove"
                @action={{fn @onRemove row}}
                @icon="trash-can"
                @title="admin.form_templates.localizations.remove"
              />
            </div>
            <label for="form-template-localization-text-{{row.key}}">
              {{i18n "admin.form_templates.localizations.translation_text"}}
            </label>
            <DExpandingTextArea
              aria-describedby="form-template-localization-example {{if
                error
                row.key
              }}"
              aria-invalid={{if error "true"}}
              autocapitalize="off"
              autocomplete="off"
              class="form-templates__localization-text"
              dir="ltr"
              id="form-template-localization-text-{{row.key}}"
              spellcheck="false"
              @input={{fn this.updateTranslations row.key}}
              @value={{row.text}}
            />
            {{#if error}}
              <DFlashMessage
                id={{row.key}}
                role="alert"
                @flash={{error}}
                @type="error"
              />
            {{/if}}
          </div>
        {{/let}}
      {{/each}}

      <DButton
        class="btn-default form-templates__add-localization"
        @action={{@onAdd}}
        @disabled={{not @sourceLocale}}
        @icon="plus"
        @label="admin.form_templates.localizations.add"
      />
    </div>
  </template>
}
