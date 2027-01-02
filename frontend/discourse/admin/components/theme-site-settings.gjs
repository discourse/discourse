import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { LinkTo } from "@ember/routing";
import DTooltip from "discourse/float-kit/components/d-tooltip";
import { ajax } from "discourse/lib/ajax";
import DAsyncContent from "discourse/ui-kit/d-async-content";
import DFilterControls from "discourse/ui-kit/d-filter-controls";
import { i18n } from "discourse-i18n";

/**
 * @typedef {{
 *   setting: string,
 *   default: unknown,
 *   description: string,
 *   humanized_name: string,
 *   themes: Array<{ theme_id: number, theme_name: string, value: unknown }>
 * } & Record<string, unknown>} ThemeSiteSettingOverrides
 */
export default class ThemeSiteSettings extends Component {
  /** @type {Record<string, ThemeSiteSettingOverrides> | null} */
  @tracked themesWithSiteSettingOverrides = null;

  /** @type {Array<{ name: undefined, value: string }> | null} */
  @tracked themeableSiteSettings = null;

  @action
  async loadThemeSiteSettings() {
    let url = "/admin/config/customize/theme-site-settings.json";
    const response = await ajax(url, {
      method: "GET",
    });
    this.themeableSiteSettings = response.themeable_site_settings.map(
      (setting) => {
        return {
          name: setting.humanized_name,
          value: setting,
        };
      }
    );
    this.themesWithSiteSettingOverrides =
      response.themes_with_site_setting_overrides;
    return this.themesWithSiteSettingOverrides;
  }

  isLastThemeSettingOverride(overrides, theme) {
    return theme === overrides.themes.at(-1);
  }

  filterableSettings(settings) {
    if (!settings) {
      return [];
    }

    const filterableSettings = [];
    for (const [settingName, overrides] of Object.entries(settings)) {
      filterableSettings.push({
        humanized_name: overrides.humanized_name,
        name: settingName,
        description: overrides.description,
        default: overrides.default,
        themeNames:
          overrides.themes?.map((t) => t.theme_name.toLowerCase()).join(",") ||
          "",
        themes: overrides.themes,
      });
    }

    return filterableSettings;
  }

  <template>
    <div class="theme-site-settings">

      <DAsyncContent @asyncData={{this.loadThemeSiteSettings}}>
        <:content as |content|>
          <DFilterControls
            @array={{this.filterableSettings content}}
            @inputPlaceholder={{i18n "admin.theme_site_settings.filter"}}
            @noResultsMessage={{i18n
              "admin.theme_site_settings.filter_no_results"
            }}
            @searchableProps={{array
              "humanized_name"
              "name"
              "description"
              "themeNames"
            }}
          >
            <:content as |filteredSettings|>
              <table class="d-table admin-theme-site-settings">
                <thead class="d-table__header">
                  <tr>
                    <th>{{i18n "admin.theme_site_settings.setting"}}</th>
                    <th>{{i18n "admin.theme_site_settings.default_value"}}</th>
                    <th>{{i18n "admin.theme_site_settings.overridden_by"}}</th>
                  </tr>
                </thead>
                <tbody>
                  {{#each filteredSettings as |fs|}}
                    <tr
                      class="admin-theme-site-settings-row d-table__row"
                      data-setting-name={{fs.name}}
                    >
                      <td
                        class="d-table__cell --overview admin-theme-site-settings-row__setting"
                      >
                        <p class="setting-label">{{fs.humanized_name}}</p>
                        <div
                          class="setting-description"
                        >{{fs.description}}</div>
                      </td>
                      <td
                        class="d-table__cell --detail admin-theme-site-settings-row__default"
                      >
                        <div class="d-table__mobile-label">
                          {{i18n "admin.theme_site_settings.default_value"}}
                        </div>
                        {{fs.default}}
                      </td>
                      <td
                        class="d-table__cell --detail admin-theme-site-settings-row__overridden"
                      >
                        <div class="d-table__mobile-label">
                          {{i18n "admin.theme_site_settings.overridden_by"}}
                        </div>
                        {{#each fs.themes as |theme|}}
                          <DTooltip>
                            <:trigger>
                              <LinkTo
                                class="theme-link"
                                data-theme-id={{theme.theme_id}}
                                @models={{array "themes" theme.theme_id}}
                                @route="adminCustomizeThemes.show"
                              >
                                {{theme.theme_name}}
                              </LinkTo>
                            </:trigger>
                            <:content>
                              {{i18n
                                "admin.theme_site_settings.overridden_value"
                                value=theme.value
                              }}
                            </:content>
                          </DTooltip>
                          {{#unless
                            (this.isLastThemeSettingOverride fs theme)
                          }},{{/unless}}
                        {{/each}}
                        {{#unless fs.themes}}
                          -
                        {{/unless}}
                      </td>
                    </tr>
                  {{/each}}
                </tbody>
              </table>
            </:content>
          </DFilterControls>
        </:content>
      </DAsyncContent>
    </div>
  </template>
}
