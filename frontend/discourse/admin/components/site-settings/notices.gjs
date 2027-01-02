import Component from "@glimmer/component";
import { service } from "@ember/service";
import { trustHTML } from "@ember/template";
import { humanizeList, sanitize } from "discourse/lib/text";
import dBasePath from "discourse/ui-kit/helpers/d-base-path";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import { i18n } from "discourse-i18n";

// The upcoming change warning quotes only these; longer values would be hard
// to read.
const QUOTABLE_TYPES = [
  "icon",
  "enum",
  "email",
  "username",
  "bool",
  "integer",
  "float",
];

/**
 * The notices under a site setting: managed by the theme, default changed by
 * an upcoming change, the settings it depends on, and the settings its
 * unsaved value would leave out of effect (linked).
 *
 * @param {SiteSetting} setting
 * @param {boolean} [showDependsOn] - whether to name the settings it depends on
 */
export default class SiteSettingNotices extends Component {
  @service adminSiteSettingStore;
  @service site;
  @service siteSettings;

  get setting() {
    return this.args.setting;
  }

  get defaultTheme() {
    return this.site.user_themes.find((theme) => theme.default);
  }

  get themeSiteSettingWarningText() {
    return trustHTML(
      i18n("admin.theme_site_settings.site_setting_warning", {
        basePath: dBasePath,
        defaultThemeName: sanitize(this.defaultTheme.name),
        defaultThemeId: this.defaultTheme.theme_id,
      })
    );
  }

  get upcomingChangeDefaultWarningText() {
    const metadata = this.setting.upcoming_change_default_override_metadata;

    if (QUOTABLE_TYPES.includes(this.setting.type)) {
      return trustHTML(
        i18n("admin.upcoming_changes.default_warning", {
          basePath: dBasePath,
          changeNamesFilter: metadata.change_setting_name,
          oldDefaultValue: metadata.old_default,
          newDefaultValue: metadata.new_default,
        })
      );
    }

    return trustHTML(
      i18n("admin.upcoming_changes.default_warning_short", {
        basePath: dBasePath,
        changeNamesFilter: metadata.change_setting_name,
      })
    );
  }

  get dependsOnNoticeText() {
    const unmet = this.adminSiteSettingStore.unmetDependencies(this.setting);
    const hasValueDependencies =
      Object.keys(this.setting.depends_on_values ?? {}).length > 0;

    if (unmet.length > 0) {
      return trustHTML(
        i18n(
          hasValueDependencies
            ? "admin.site_settings.depends_on_values_unmet_notice"
            : "admin.site_settings.depends_on_unmet_notice",
          {
            count: unmet.length,
            dependencyLinks: humanizeList(
              unmet.map((name) => this.#dependencyLink(name))
            ),
          }
        )
      );
    }

    return trustHTML(
      i18n(
        hasValueDependencies
          ? "admin.site_settings.depends_on_values_notice"
          : "admin.site_settings.depends_on_notice",
        {
          count: this.setting.depends_on.length,
          dependencyLinks: this.setting.depends_on
            .map((name) => this.#dependencyLink(name))
            .join(", "),
        }
      )
    );
  }

  get unmetDependents() {
    return this.adminSiteSettingStore.unmetDependents(this.setting);
  }

  get dependentsNoticeText() {
    return trustHTML(
      i18n("admin.site_settings.dependents_notice", {
        count: this.unmetDependents.length,
        dependentLinks: humanizeList(
          this.unmetDependents.map((dependent) =>
            this.#settingLink(dependent.setting, dependent.humanized_name)
          )
        ),
      })
    );
  }

  #dependencyLink(name) {
    const index = this.setting.depends_on.indexOf(name);
    return this.#settingLink(
      name,
      this.setting.depends_on_humanized_names?.[index]
    );
  }

  #settingLink(name, humanizedName) {
    const label = sanitize(humanizedName || name.replaceAll("_", " "));
    const encodedName = encodeURIComponent(name);
    const upcomingChanges = this.siteSettings.currentUserUpcomingChanges ?? {};
    const destination = Object.hasOwn(upcomingChanges, name)
      ? `/admin/config/upcoming-changes?changeNamesFilter=${encodedName}`
      : `/admin/site_settings/category/all_results?filter=${encodedName}`;
    return `<a href="${dBasePath()}${destination}">${label}</a>`;
  }

  <template>
    {{#if this.setting.themeable}}
      <div class="setting-override-warning setting-theme-warning">
        <p class="setting-theme-warning__text">
          {{dIcon "paintbrush"}}
          {{this.themeSiteSettingWarningText}}
        </p>
      </div>
    {{/if}}
    {{#if this.setting.upcoming_change_default_override_metadata}}
      <div class="setting-override-warning setting-upcoming-change-warning">
        <p class="setting-upcoming-change-warning__text">
          {{dIcon "flask"}}
          {{this.upcomingChangeDefaultWarningText}}
        </p>
      </div>
    {{/if}}
    {{#if @showDependsOn}}
      <div class="setting-override-warning setting-depends-on-notice">
        <p class="setting-depends-on-notice__text">
          {{dIcon "link"}}
          {{this.dependsOnNoticeText}}
        </p>
      </div>
    {{/if}}
    {{#if this.unmetDependents.length}}
      <div class="setting-override-warning setting-dependents-notice">
        <p class="setting-dependents-notice__text">
          {{dIcon "link-slash"}}
          {{this.dependentsNoticeText}}
        </p>
      </div>
    {{/if}}
  </template>
}
