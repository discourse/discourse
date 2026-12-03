import Component from "@glimmer/component";
import { get, hash } from "@ember/helper";
import { service } from "@ember/service";
import PluginOutlet from "discourse/components/plugin-outlet";
import SettingDefinitionField from "discourse/components/setting-definition-field";
import lazyHash from "discourse/helpers/lazy-hash";
import { bind } from "discourse/lib/decorators";
import ComboBox from "discourse/select-kit/components/combo-box";
import DSelectLocale from "discourse/ui-kit/select/recipes/locales/d-select-locale";
import { i18n } from "discourse-i18n";

export default class EditCategoryTypeSchemaFields extends Component {
  @service siteSettings;

  get schema() {
    return (
      this.args.category?.getType(this.args.categoryType)
        ?.configuration_schema ?? []
    );
  }

  get hasCustomFields() {
    return this.schema.category_custom_fields?.some((entry) =>
      this.isFieldVisible(entry)
    );
  }

  get hasCategorySettings() {
    return this.schema.category_settings?.some((entry) =>
      this.isFieldVisible(entry)
    );
  }

  get hasSiteTexts() {
    return this.schema.site_texts?.some((entry) => this.isFieldVisible(entry));
  }

  get hasSiteSettings() {
    const settings = this.args.transientData?.category_type_site_settings;
    return this.schema.site_settings?.some(
      (entry) => !entry.depends_on || settings?.[entry.depends_on]
    );
  }

  get className() {
    let classes = [
      "edit-category-type-schema-fields",
      `--category-type-${this.args.categoryType}`,
    ];
    if (this.args.active) {
      classes.push("active");
    }
    if (!this.hasCustomFields && !this.hasCategorySettings) {
      classes.push("--site-settings-only");
    }
    return classes.join(" ");
  }

  @bind
  groupEntries(entries) {
    const groups = [];
    const byDependsOn = new Map();

    entries?.forEach((entry) => {
      const dependsOn = entry.depends_on || null;
      let group = byDependsOn.get(dependsOn);
      if (!group) {
        group = { dependsOn, entries: [] };
        byDependsOn.set(dependsOn, group);
        groups.push(group);
      }
      group.entries.push(entry);
    });

    return groups;
  }

  @bind
  shouldDisplayField(entry) {
    if (this.args.category.isCreated) {
      return entry.show_on_edit;
    }

    return entry.show_on_create;
  }

  @bind
  dependencyMet(entry) {
    if (!entry.depends_on) {
      return true;
    }

    const data = this.args.transientData ?? {};
    const value =
      data.custom_fields?.[entry.depends_on] ??
      data.category_type_site_settings?.[entry.depends_on] ??
      data.category_type_settings?.[entry.depends_on];

    return value === true || value === "true";
  }

  @bind
  isFieldVisible(entry) {
    return this.shouldDisplayField(entry) && this.dependencyMet(entry);
  }

  <template>
    <PluginOutlet
      @name="edit-category-type-settings"
      @outletArgs={{lazyHash
        category=@category
        categoryType=@categoryType
        form=@form
        registerAfterReset=@registerAfterReset
        registerValidator=@registerValidator
        transientData=@transientData
      }}
    >
      <div class={{this.className}}>
        {{#if this.hasCustomFields}}
          <@form.Section>
            <@form.Object @name="custom_fields" as |customFields|>
              {{#each this.schema.category_custom_fields as |entry|}}
                {{#if (this.isFieldVisible entry)}}
                  <SettingDefinitionField
                    @definition={{entry}}
                    @form={{customFields}}
                  />
                {{/if}}
              {{/each}}
            </@form.Object>
          </@form.Section>
        {{/if}}

        {{#if this.hasCategorySettings}}
          <@form.Section>
            <@form.Object @name="category_type_settings" as |categorySettings|>
              {{#each this.schema.category_settings as |entry|}}
                {{#if (this.isFieldVisible entry)}}
                  <SettingDefinitionField
                    @definition={{entry}}
                    @form={{categorySettings}}
                  />
                {{/if}}
              {{/each}}
            </@form.Object>
          </@form.Section>
        {{/if}}

        {{yield to="beforeSiteSettings"}}

        {{#if (or this.hasSiteSettings this.hasSiteTexts)}}
          <@form.Emphasis
            @subtitle={{i18n "category.settings_apply_to_all_of_type_warning"}}
            @title={{i18n "category.type_settings_schema.site_settings"}}
          >
            {{#if this.hasSiteTexts}}
              <@form.Object @name="site_texts" as |siteTexts|>
                {{#each this.schema.site_texts as |entry|}}
                  {{#if (this.isFieldVisible entry)}}
                    <siteTexts.Field
                      @description={{entry.description}}
                      @disabled={{@isLoadingSiteTextsLocale}}
                      @format="large"
                      @labelFormat="full"
                      @name={{entry.name}}
                      @title={{entry.label}}
                      @type="input"
                      as |field|
                    >
                      <div class="schema-site-text">
                        {{#if @availableLocales}}
                          {{! TODO (select-kit-replacement-cleanup): Remove the legacy branch after rollout. }}
                          {{#if this.siteSettings.enable_new_select_controls}}
                            <DSelectLocale
                              class="schema-site-text__locale"
                              @clearMode="never"
                              @locales={{@availableLocales}}
                              @onChange={{@switchSiteTextsLocale}}
                              @value={{@siteTextsLocale}}
                            />
                          {{else}}
                            <ComboBox
                              class="schema-site-text__locale"
                              @content={{@availableLocales}}
                              @onChange={{@switchSiteTextsLocale}}
                              @options={{hash filterable=true}}
                              @value={{@siteTextsLocale}}
                              @valueProperty="value"
                            />
                          {{/if}}
                        {{/if}}
                        <field.Control />
                      </div>
                    </siteTexts.Field>
                  {{/if}}
                {{/each}}
              </@form.Object>
            {{/if}}

            <@form.Object
              @name="category_type_site_settings"
              as |siteSettings data|
            >
              {{#each (this.groupEntries this.schema.site_settings) as |group|}}
                {{#if group.dependsOn}}
                  {{#if (get data group.dependsOn)}}
                    <div class="--dependent">
                      <div class="--dependent-border"></div>
                      <div class="--dependent-fields">
                        {{#each group.entries as |entry|}}
                          <SettingDefinitionField
                            @definition={{entry}}
                            @form={{siteSettings}}
                          />
                        {{/each}}
                      </div>
                    </div>
                  {{/if}}
                {{else}}
                  {{#each group.entries as |entry|}}
                    <SettingDefinitionField
                      @definition={{entry}}
                      @form={{siteSettings}}
                    />
                  {{/each}}
                {{/if}}
              {{/each}}
            </@form.Object>
          </@form.Emphasis>
        {{/if}}
      </div>
    </PluginOutlet>
  </template>
}
