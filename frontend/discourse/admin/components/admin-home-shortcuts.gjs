import Component from "@glimmer/component";
import { concat } from "@ember/helper";
import { action } from "@ember/object";
import { service } from "@ember/service";
import { explorePages } from "discourse/admin/lib/admin-ia-explore";
import { findAdminIaFeature } from "discourse/admin/lib/admin-ia-registry";
import getURL from "discourse/lib/get-url";
import { showCreateInviteModal } from "discourse/lib/invite-modal";
import DButton from "discourse/ui-kit/d-button";
import { i18n } from "discourse-i18n";

const EXPLORE_LIMIT = 3;
const FAVORITES_LIMIT = 3;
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

// Spike: the row of pills under Home's search (PM posts 412 and 438): how many
// problems there are, Home's own, each only for those who can use it, the first
// favorites, then this week's features to explore, none of them in `@recent`.
export default class AdminHomeShortcuts extends Component {
  @service adminFeaturesFavorites;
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

  // One that's already a pill isn't repeated.
  get favorites() {
    const urls = homeShortcutUrls(this.currentUser, this.router);
    return this.adminFeaturesFavorites.pages
      .filter(({ url }) => !urls.includes(url))
      .slice(0, FAVORITES_LIMIT);
  }

  get explore() {
    return explorePages({
      user: this.currentUser,
      known: [...this.args.recent, ...this.adminFeaturesFavorites.pages],
      router: this.router,
    }).slice(0, EXPLORE_LIMIT);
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
      {{#each this.favorites key="url" as |page|}}
        <li>
          <DButton
            class="btn-default btn-small admin-home__shortcut --favorite"
            title={{page.title}}
            @href={{getURL page.url}}
            @icon={{page.icon}}
            @translatedLabel={{page.title}}
          />
        </li>
      {{/each}}
      {{#each this.explore key="id" as |page|}}
        <li>
          <DButton
            class="btn-default btn-small admin-home__shortcut --explore"
            title={{page.description}}
            @href={{getURL page.url}}
            @icon={{page.icon}}
            @translatedLabel={{page.title}}
          />
        </li>
      {{/each}}
    </ul>
  </template>
}
