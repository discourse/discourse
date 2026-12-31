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

const TABS = {
  whats_new: { item: "updates", tab: "what-s-new", icon: "gift" },
  upcoming_changes: { item: "updates", tab: "upcoming-changes", icon: "flask" },
};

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

// The admin URLs Home's own shortcuts open for this staff member.
export function homeShortcutUrls(user, router) {
  const tabs = Object.values(TABS)
    .filter(({ item, tab }) =>
      findAdminIaFeature(item, user)?.item.tabs?.some(({ id }) => id === tab)
    )
    .map(({ item, tab }) => `/admin/features/${item}/${tab}`);
  return [accountUrl(user, router), ...tabs].filter(Boolean);
}

// Spike: the row of pills under Home's search (PM post 445): how many problems
// there are, the `@recent` pages, then those always there, each only for those
// who can use it.
export default class AdminHomeShortcuts extends Component {
  @service currentUser;
  @service router;

  problemsUrl = getURL("/admin/features/problem-checks/problems");

  get shortcuts() {
    const urls = homeShortcutUrls(this.currentUser, this.router);
    const account = accountUrl(this.currentUser, this.router);
    const tabs = Object.entries(TABS)
      .map(([id, { item, tab, icon }]) => ({
        id,
        icon,
        href: `/admin/features/${item}/${tab}`,
      }))
      .filter(({ href }) => urls.includes(href))
      .map((shortcut) => ({ ...shortcut, href: getURL(shortcut.href) }));

    return [
      this.currentUser.can_invite_to_forum && {
        id: "invite",
        icon: "user-plus",
        action: this.invite,
      },
      account && {
        id: "manage_account",
        icon: "id-card",
        href: getURL(account),
      },
      ...tabs,
      this.support,
    ].filter(Boolean);
  }

  // Hosting can give Support tabs; otherwise point at community support.
  get support() {
    const hosted = findAdminIaFeature("support", this.currentUser);
    return {
      id: "support",
      icon: "circle-question",
      href: hosted ? getURL("/admin/features/support") : COMMUNITY_SUPPORT_URL,
      external: !hosted,
    };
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
    </ul>
  </template>
}
