import Component from "@glimmer/component";
import { concat } from "@ember/helper";
import { action } from "@ember/object";
import { service } from "@ember/service";
import { findAdminIaFeature } from "discourse/admin/lib/admin-ia-registry";
import getURL from "discourse/lib/get-url";
import { showCreateInviteModal } from "discourse/lib/invite-modal";
import DButton from "discourse/ui-kit/d-button";
import { i18n } from "discourse-i18n";

const COMMUNITY_SUPPORT_URL = "https://meta.discourse.org";

const RECENT_ACTIVITY = {
  id: "recent",
  icon: "clock-rotate-left",
  url: "/admin/history",
};
const RECENT_CHANGES_URL = "/admin/recent-changes";

// The page hosting adds, or its feature's once that has tabs; sites Discourse
// doesn't host have neither.
const ACCOUNT_URL = "/admin/manage-account";
// The route of admin URLs that no page has.
const NO_PAGE = "adminRetired";

function accountUrl(user, router) {
  if (!user.admin) {
    return;
  }
  if (router.recognize(getURL(ACCOUNT_URL)).name !== NO_PAGE) {
    return ACCOUNT_URL;
  }
  const item = findAdminIaFeature("manage-account", user)?.item;
  return item?.tabs?.length
    ? `/admin/features/manage-account/${item.tabs[0].id}`
    : undefined;
}

// A pill for a feature's tab, for those who have it.
function tabShortcut(user, id, icon, itemId, tabId) {
  const tabs = findAdminIaFeature(itemId, user)?.item.tabs ?? [];
  return (
    tabs.some((tab) => tab.id === tabId) && {
      id,
      icon,
      url: `/admin/features/${itemId}/${tabId}`,
    }
  );
}

// Hosting can give Support tabs; otherwise point at community support.
function supportShortcut(user) {
  const hosted = findAdminIaFeature("support", user);
  return {
    id: "support",
    icon: "circle-question",
    url: hosted ? "/admin/features/support" : COMMUNITY_SUPPORT_URL,
    external: !hosted,
  };
}

// The pills always on Home, each only for the staff who can use it. Recent
// leads to all of the recent pages after it.
function homeShortcuts(user, router) {
  const account = accountUrl(user, router);
  return [
    tabShortcut(user, "dashboard", "gauge-high", "dashboard", "highlights"),
    user.can_invite_to_forum && { id: "invite", icon: "user-plus" },
    account && { id: "manage_account", icon: "id-card", url: account },
    tabShortcut(user, "whats_new", "gift", "updates", "what-s-new"),
    tabShortcut(
      user,
      "upcoming_changes",
      "flask",
      "updates",
      "upcoming-changes"
    ),
    supportShortcut(user),
    RECENT_ACTIVITY,
  ].filter(Boolean);
}

// The admin URLs those pills open, with Recent's other tab.
export function homeShortcutUrls(user, router) {
  return homeShortcuts(user, router)
    .filter(({ url, external }) => url && !external)
    .map(({ url }) => url)
    .concat(RECENT_CHANGES_URL);
}

// Spike: the row of pills under Home's search (PM post 448): how many problems
// there are, those always there, then the `@recent` pages.
export default class AdminHomeShortcuts extends Component {
  @service currentUser;
  @service router;

  problemsUrl = getURL("/admin/features/problem-checks/problems");

  get shortcuts() {
    return homeShortcuts(this.currentUser, this.router).map(
      ({ url, ...shortcut }) =>
        url
          ? { ...shortcut, href: shortcut.external ? url : getURL(url) }
          : { ...shortcut, action: this.invite }
    );
  }

  @action
  invite() {
    showCreateInviteModal(this, { model: { invites: [] } });
  }

  <template>
    <ul class="admin-home__shortcuts">
      {{#if @problemCount}}
        <li>
          <DButton
            class="btn-default btn-small admin-home__shortcut --problems"
            @href={{this.problemsUrl}}
            @icon="triangle-exclamation"
            @translatedLabel={{i18n
              "admin.new_navigation.home.problems"
              count=@problemCount
            }}
          />
        </li>
      {{/if}}
      {{#each this.shortcuts key="id" as |shortcut|}}
        <li>
          <DButton
            class="btn-default btn-small admin-home__shortcut"
            data-shortcut={{shortcut.id}}
            rel={{if shortcut.external "noopener noreferrer"}}
            target={{if shortcut.external "_blank"}}
            @action={{shortcut.action}}
            @href={{shortcut.href}}
            @icon={{shortcut.icon}}
            @translatedLabel={{i18n
              (concat "admin.new_navigation.home.shortcuts." shortcut.id)
            }}
          />
        </li>
      {{/each}}
      {{#each @recent key="url" as |page|}}
        <li>
          <DButton
            class="btn-default btn-small admin-home__shortcut --recent"
            title={{page.title}}
            @href={{getURL page.url}}
            @icon={{page.icon}}
            @translatedLabel={{page.title}}
          />
        </li>
      {{/each}}
    </ul>
  </template>
}
