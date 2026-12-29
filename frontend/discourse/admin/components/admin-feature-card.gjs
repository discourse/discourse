import Component from "@glimmer/component";
import { service } from "@ember/service";
import AdminFeatureModeratorBadge from "discourse/admin/components/admin-feature-moderator-badge";
import AdminFeatureStatus from "discourse/admin/components/admin-feature-status";
import {
  firstTab,
  leavesAdmin,
  opensElsewhere,
  tabUrl,
} from "discourse/admin/lib/admin-ia-destination";
import { shortcutPath } from "discourse/admin/lib/admin-ia-registry";
import { toggleSettingFor } from "discourse/lib/admin-ia-sections";
import getURL from "discourse/lib/get-url";
import DPill from "discourse/ui-kit/d-pill";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import { i18n } from "discourse-i18n";

// On the AI page every card is AI; the badge marks AI features elsewhere.
function aiBadge(item, sectionId) {
  return item.ai && sectionId !== "ai";
}

function showTabs(tabs) {
  return tabs?.length > 1;
}

/**
 * A card on a page of cards: a feature (`@item`), which opens its first tab
 * and lists the others, or with `@tab` one of the feature's tabs.
 */
export default class AdminFeatureCard extends Component {
  @service adminFeatureToggles;
  @service currentUser;
  @service router;

  tabHref = (tab) => tabUrl(this.args.item, tab, this.router);

  // What the card is named after.
  get subject() {
    return this.args.tab ?? this.args.item;
  }

  // Once a feature is on and set up, a tab that only sets it up isn't where
  // you're going.
  get opens() {
    const { item, tab } = this.args;
    const first = firstTab(item);
    if (tab || !first?.setupOnly || !item.tabs[1]) {
      return tab ?? first;
    }
    return this.adminFeatureToggles.isSetUp(toggleSettingFor(item.id))
      ? item.tabs[1]
      : first;
  }

  // Shortcuts go to their canonical item. A tab that is a page elsewhere (a
  // list or an editor) goes straight to that page.
  get href() {
    const { item } = this.args;
    return item.shortcut
      ? getURL(shortcutPath(item, this.currentUser))
      : this.tabHref(this.opens);
  }

  // Invites and Domain are placeholders until they're built.
  get comingSoon() {
    const { item, tab } = this.args;
    const tabs = tab ? [tab] : (item.tabs ?? []);
    return tabs.length > 0 && tabs.every(({ stub }) => stub);
  }

  get leavesAdmin() {
    const { item } = this.args;
    if (item.shortcut) {
      return false;
    }
    return opensElsewhere(item, this.opens) && leavesAdmin(this.opens);
  }

  // A shortcut to a feature of another section says so; one to a tab of a
  // feature of its own section (What's new) is a card like the rest.
  get livesElsewhere() {
    const { item } = this.args;
    return item.shortcut && Boolean(item.canonicalSection);
  }

  <template>
    <div
      class="admin-feature-card {{if this.livesElsewhere '--shortcut'}}"
      data-feature-id={{@item.id}}
      data-tab-id={{@tab.id}}
    >
      <div class="admin-feature-card__header">
        <span class="admin-feature-card__icon">{{dIcon
            (or @tab.icon @item.icon)
          }}</span>
        <h3 class="admin-feature-card__title">
          <a
            class="admin-feature-card__link"
            href={{this.href}}
          >{{this.subject.name}}</a>
        </h3>
        {{#if this.comingSoon}}
          <DPill
            class="admin-feature-card__badge --soon"
            @label={{i18n "admin.new_navigation.tab.coming_soon"}}
            @type="neutral"
          />
        {{/if}}
        {{#if this.subject.isNew}}
          <DPill
            class="admin-feature-card__badge"
            @label={{i18n "admin.new_navigation.card.new"}}
            @type="success"
          />
        {{/if}}
        {{#if (aiBadge this.subject @sectionId)}}
          <DPill
            class="admin-feature-card__badge --ai"
            @label={{i18n "admin.new_navigation.card.ai"}}
            @type="info"
          />
        {{/if}}
        {{#unless @tab}}
          <AdminFeatureStatus @item={{@item}} />
        {{/unless}}
        {{#unless @hideModeratorBadge}}
          <AdminFeatureModeratorBadge @item={{this.subject}} />
        {{/unless}}
        {{#if (or this.livesElsewhere this.leavesAdmin)}}
          <span class="admin-feature-card__shortcut">{{dIcon
              "arrow-right"
            }}</span>
        {{/if}}
      </div>
      {{#if this.subject.description}}
        <p
          class="admin-feature-card__description"
        >{{this.subject.description}}</p>
      {{/if}}
      {{#if @item.shortcut}}
        {{#if @item.canonicalSectionName}}
          <p class="admin-feature-card__lives-in">{{i18n
              "admin.new_navigation.card.lives_in"
              section=@item.canonicalSectionName
            }}</p>
        {{/if}}
      {{else if (showTabs this.subject.tabs)}}
        <ul class="admin-feature-card__tabs">
          {{#each this.subject.tabs as |tab|}}
            <li class="admin-feature-card__tab">
              <a href={{this.tabHref tab}}>{{tab.name}}</a>
            </li>
          {{/each}}
        </ul>
      {{/if}}
    </div>
  </template>
}
