import Component from "@glimmer/component";
import { service } from "@ember/service";
import AdminFeatureModeratorBadge from "discourse/admin/components/admin-feature-moderator-badge";
import AdminFeatureToggle from "discourse/admin/components/admin-feature-toggle";
import {
  firstTab,
  leavesAdmin,
  opensElsewhere,
} from "discourse/admin/lib/admin-ia-destination";
import { toggleSettingFor } from "discourse/admin/lib/admin-ia-toggles";
import getURL from "discourse/lib/get-url";
import DPill from "discourse/ui-kit/d-pill";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import { i18n } from "discourse-i18n";

const MAX_TABS = 4;

function visibleTabs(tabs) {
  return (tabs ?? []).slice(0, MAX_TABS);
}

function hiddenTabCount(tabs) {
  return Math.max((tabs ?? []).length - MAX_TABS, 0);
}

// On the AI page every card is AI; the badge marks AI features elsewhere.
function aiBadge(item, sectionId) {
  return item.ai && sectionId !== "ai";
}

function showTabs(tabs) {
  return tabs?.length > 1;
}

export default class AdminFeatureCard extends Component {
  @service router;

  // A section's card (L4) lists its features; a feature's card, its tabs.
  tabHref = (tab) => {
    const { item, sectionId } = this.args;
    if (item.sectionCard) {
      return getURL(`/admin/features/${item.id}/${tab.id}`);
    }
    if (opensElsewhere(item, tab)) {
      return tab.href
        ? getURL(tab.href)
        : this.router.urlFor(tab.route, ...(tab.routeModels ?? []));
    }
    return getURL(`/admin/features/${sectionId}/${item.id}/${tab.id}`);
  };

  // Shortcuts go to their canonical item. An item whose first tab is a page
  // elsewhere (a list or an editor) goes straight to that page.
  get href() {
    const { item, sectionId } = this.args;
    if (item.sectionCard) {
      return getURL(`/admin/features/${item.id}`);
    }
    if (item.shortcut) {
      const tab = item.canonicalTab ? `/${item.canonicalTab}` : "";
      return getURL(
        `/admin/features/${item.canonicalSection}/${item.canonicalItem}${tab}`
      );
    }

    const tab = firstTab(item);
    if (opensElsewhere(item, tab)) {
      return tab.href
        ? getURL(tab.href)
        : this.router.urlFor(tab.route, ...(tab.routeModels ?? []));
    }
    return getURL(`/admin/features/${sectionId}/${item.id}`);
  }

  // Invites and Domain are placeholders until they're built.
  get comingSoon() {
    const tabs = this.args.item.tabs ?? [];
    return tabs.length > 0 && tabs.every((tab) => tab.stub);
  }

  get leavesAdmin() {
    const { item } = this.args;
    return !item.shortcut && !item.sectionCard && leavesAdmin(firstTab(item));
  }

  get tabs() {
    return this.args.item.sectionCard
      ? this.args.item.features
      : this.args.item.tabs;
  }

  <template>
    <div
      class="admin-feature-card
        {{if @item.shortcut '--shortcut'}}
        {{if @item.sectionCard '--section'}}"
      data-feature-id={{@item.id}}
    >
      <div class="admin-feature-card__header">
        <span class="admin-feature-card__icon">{{dIcon @item.icon}}</span>
        <h3 class="admin-feature-card__title">
          <a
            class="admin-feature-card__link"
            href={{this.href}}
          >{{@item.name}}</a>
        </h3>
        {{#if this.comingSoon}}
          <DPill
            class="admin-feature-card__badge --soon"
            @label={{i18n "admin.new_navigation.tab.coming_soon"}}
            @type="neutral"
          />
        {{/if}}
        {{#if @item.isNew}}
          <DPill
            class="admin-feature-card__badge"
            @label={{i18n "admin.new_navigation.card.new"}}
            @type="success"
          />
        {{/if}}
        {{#if (aiBadge @item @sectionId)}}
          <DPill
            class="admin-feature-card__badge --ai"
            @label={{i18n "admin.new_navigation.card.ai"}}
            @type="info"
          />
        {{/if}}
        {{#unless @hideModeratorBadge}}
          <AdminFeatureModeratorBadge @item={{@item}} />
        {{/unless}}
        {{#if (or @item.shortcut this.leavesAdmin)}}
          <span class="admin-feature-card__shortcut">{{dIcon
              "arrow-right"
            }}</span>
        {{/if}}
      </div>
      {{#if @item.description}}
        <p class="admin-feature-card__description">{{@item.description}}</p>
      {{/if}}
      {{#if @item.shortcut}}
        {{#if @item.canonicalSectionName}}
          <p class="admin-feature-card__lives-in">{{i18n
              "admin.new_navigation.card.lives_in"
              section=@item.canonicalSectionName
            }}</p>
        {{/if}}
      {{else if (showTabs this.tabs)}}
        <ul class="admin-feature-card__tabs">
          {{#each (visibleTabs this.tabs) as |tab|}}
            <li class="admin-feature-card__tab">
              <a href={{this.tabHref tab}}>{{tab.name}}</a>
            </li>
          {{/each}}
          {{#if (hiddenTabCount this.tabs)}}
            <li class="admin-feature-card__tab --more">+{{hiddenTabCount
                this.tabs
              }}</li>
          {{/if}}
        </ul>
      {{/if}}
      {{#unless (or @item.shortcut @item.sectionCard)}}
        <AdminFeatureToggle
          @name={{@item.name}}
          @setting={{toggleSettingFor @item.id}}
        />
      {{/unless}}
    </div>
  </template>
}
