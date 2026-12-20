import Component from "@glimmer/component";
import { service } from "@ember/service";
import { trustHTML } from "@ember/template";
import { sanitize } from "discourse/lib/text";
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
 * an upcoming change, and the settings it depends on (linked).
 *
 * @param {SiteSetting} setting
 * @param {boolean} [showDependsOn] - whether to name the settings it depends on
 */
export default class SiteSettingNotices extends Component {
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
    const path = dBasePath();
    const upcomingChanges = this.siteSettings.currentUserUpcomingChanges ?? {};
    const links = this.setting.depends_on
      .map((name, index) => {
        const label = sanitize(
          this.setting.depends_on_humanized_names?.[index] ||
            name.replaceAll("_", " ")
        );
        const encodedName = encodeURIComponent(name);
        const destination = Object.hasOwn(upcomingChanges, name)
          ? `/admin/config/upcoming-changes?changeNamesFilter=${encodedName}`
          : `/admin/site_settings/category/all_results?filter=${encodedName}`;
        return `<a href="${path}${destination}">${label}</a>`;
      })
      .join(", ");
    const translationKey =
      Object.keys(this.setting.depends_on_values ?? {}).length > 0
        ? "admin.site_settings.depends_on_values_notice"
        : "admin.site_settings.depends_on_notice";

    return trustHTML(
      i18n(translationKey, {
        count: this.setting.depends_on.length,
        dependencyLinks: links,
      })
    );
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
  </template>
}
