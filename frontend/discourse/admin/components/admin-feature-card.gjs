import Component from "@glimmer/component";
import { cached } from "@glimmer/tracking";
import { service } from "@ember/service";
import AdminFeatureModeratorBadge from "discourse/admin/components/admin-feature-moderator-badge";
import AdminFeatureToggle from "discourse/admin/components/admin-feature-toggle";
import {
  featureTabHref,
  featureUrl,
  productUrl,
} from "discourse/admin/lib/admin-ia-destination";
import {
  featurePage,
  featureSettingNames,
} from "discourse/admin/lib/admin-ia-registry";
import { toggleSettingFor } from "discourse/admin/lib/admin-ia-toggles";
import getURL from "discourse/lib/get-url";
import dConcatClass from "discourse/ui-kit/helpers/d-concat-class";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import { i18n } from "discourse-i18n";

const MAX_CONTENTS = 4;

// Spike: a feature on a hub page. The whole card opens the feature; its
// footer says whether the feature is on and what opening it leads to.
export default class AdminFeatureCard extends Component {
  @service adminFeatureSettings;
  @service adminFeatureToggles;
  @service currentUser;
  @service router;

  constructor() {
    super(...arguments);
    if (this.toggleSetting && this.currentUser?.admin) {
      this.adminFeatureToggles.load();
    }
  }

  @cached
  get page() {
    return featurePage(this.args.item);
  }

  get toggleSetting() {
    return this.args.item.shortcut ? null : toggleSettingFor(this.args.item.id);
  }

  // Shortcuts go to their canonical item, and a product to its own pages.
  get href() {
    const { item, sectionId } = this.args;
    if (item.shortcut) {
      const tab = item.canonicalTab ? `/${item.canonicalTab}` : "";
      return getURL(
        `/admin/features/${item.canonicalSection}/${item.canonicalItem}${tab}`
      );
    }
    if (this.page.shape === "product") {
      return productUrl(this.router, item) ?? featureUrl(sectionId, item);
    }
    return featureUrl(sectionId, item);
  }

  // The sections of a settings area, or the tabs of a tool.
  get contents() {
    const { item, sectionId } = this.args;
    const { shape, listTabs, sections, settingsTab } = this.page;
    const url = featureUrl(sectionId, item);

    let entries = [];
    if (shape === "area") {
      entries = sections.map(({ id, name }) => ({
        id,
        name,
        href: `${url}#${id}`,
      }));
    } else if (shape === "tool") {
      entries = [
        ...listTabs.map((tab) => ({
          id: tab.id,
          name: tab.name,
          href: featureTabHref(this.router, sectionId, item, tab),
        })),
        settingsTab && { ...settingsTab, href: `${url}/${settingsTab.id}` },
      ].filter(Boolean);
    }
    return entries.length > 1 ? entries : [];
  }

  get visibleContents() {
    return this.contents.slice(0, MAX_CONTENTS);
  }

  get hiddenContentsCount() {
    return Math.max(this.contents.length - MAX_CONTENTS, 0);
  }

  // Moderators can't read site settings, so a feature with a switch shows
  // them no status.
  get status() {
    const setting = this.toggleSetting;
    if (setting && !this.currentUser?.admin) {
      return null;
    }
    if (setting && !this.adminFeatureToggles.loaded) {
      return null;
    }
    if (setting && this.adminFeatureToggles.has(setting)) {
      return "switch";
    }
    return this.args.item.perTheme ? "per-theme" : "always-on";
  }

  // A tool with one list is named after it, unless that list is the
  // feature's only page (a tab called "Settings").
  get manageName() {
    const { listTabs } = this.page;
    const [list] = listTabs;
    return listTabs.length === 1 && list.id !== "settings"
      ? list.name
      : this.args.item.name;
  }

  get destination() {
    const { item } = this.args;
    const { shape } = this.page;
    if (shape === "product") {
      return {
        label: i18n("admin.new_navigation.card.open_product", {
          name: item.name,
        }),
        icon: "up-right-from-square",
      };
    }

    const summary = this.currentUser?.admin
      ? this.adminFeatureSettings.summary(featureSettingNames(item))
      : null;
    if (shape === "tool" || !summary) {
      return {
        label: i18n("admin.new_navigation.card.manage", {
          name: this.manageName,
        }),
        icon: "angle-right",
      };
    }
    return { label: summary, icon: "angle-right" };
  }

  <template>
    <div
      class={{dConcatClass
        "admin-feature-card"
        (if @item.shortcut "--shortcut")
      }}
      data-feature-id={{@item.id}}
      data-feature-shape={{unless @item.shortcut this.page.shape}}
    >
      <div class="admin-feature-card__header">
        <span class="admin-feature-card__icon">{{dIcon @item.icon}}</span>
        <h3 class="admin-feature-card__title">
          <a
            class="admin-feature-card__link"
            href={{this.href}}
          >{{@item.name}}</a>
        </h3>
        {{#if @item.isNew}}
          <span class="admin-feature-card__badge">{{i18n
              "admin.new_navigation.card.new"
            }}</span>
        {{/if}}
        {{#if @item.ai}}
          <span class="admin-feature-card__badge --ai">{{i18n
              "admin.new_navigation.card.ai"
            }}</span>
        {{/if}}
        {{#unless @hideModeratorBadge}}
          <AdminFeatureModeratorBadge @item={{@item}} />
        {{/unless}}
        {{#if @item.shortcut}}
          <span class="admin-feature-card__shortcut">{{dIcon
              "arrow-right"
            }}</span>
        {{/if}}
      </div>
      {{#if @item.description}}
        <p class="admin-feature-card__description">{{@item.description}}</p>
      {{/if}}
      {{#if @matches.names.length}}
        <p class="admin-feature-card__matches">
          <span class="admin-feature-card__matches-label">{{i18n
              "admin.new_navigation.card.matching_settings"
            }}</span>
          {{#each @matches.names as |name|}}
            <span class="admin-feature-card__match">{{name}}</span>
          {{/each}}
          {{#if @matches.more}}
            <span class="admin-feature-card__match --more">{{i18n
                "admin.new_navigation.card.more"
                count=@matches.more
              }}</span>
          {{/if}}
        </p>
      {{/if}}
      {{#if @item.shortcut}}
        <p class="admin-feature-card__lives-in">{{i18n
            "admin.new_navigation.card.lives_in"
            section=@item.canonicalSectionName
          }}</p>
      {{else}}
        {{#if this.contents.length}}
          <ul class="admin-feature-card__contents">
            {{#each this.visibleContents as |entry|}}
              <li class="admin-feature-card__content">
                <a href={{entry.href}}>{{entry.name}}</a>
              </li>
            {{/each}}
            {{#if this.hiddenContentsCount}}
              <li class="admin-feature-card__content --more">{{i18n
                  "admin.new_navigation.card.more"
                  count=this.hiddenContentsCount
                }}</li>
            {{/if}}
          </ul>
        {{/if}}
        <div class="admin-feature-card__footer">
          <div class="admin-feature-card__status">
            {{#if (eq this.status "switch")}}
              <AdminFeatureToggle
                @name={{@item.name}}
                @setting={{this.toggleSetting}}
              />
            {{else if (eq this.status "per-theme")}}
              {{i18n "admin.new_navigation.card.per_theme"}}
            {{else if (eq this.status "always-on")}}
              {{i18n "admin.new_navigation.card.always_on"}}
            {{/if}}
          </div>
          <span class="admin-feature-card__destination">
            {{this.destination.label}}
            {{dIcon this.destination.icon}}
          </span>
        </div>
      {{/if}}
    </div>
  </template>
}
