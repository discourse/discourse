import Component from "@glimmer/component";
import { concat } from "@ember/helper";
import { action } from "@ember/object";
import { service } from "@ember/service";
import StartBackupModal from "discourse/admin/components/modal/start-backup";
import { findAdminIaFeature } from "discourse/admin/lib/admin-ia-registry";
import getURL from "discourse/lib/get-url";
import { showCreateInviteModal } from "discourse/lib/invite-modal";
import DButton from "discourse/ui-kit/d-button";
import { i18n } from "discourse-i18n";

const COMMUNITY_SUPPORT_URL = "https://meta.discourse.org";

const TABS = {
  whats_new: { item: "updates", tab: "what-s-new", icon: "gift" },
  upcoming_changes: { item: "updates", tab: "upcoming-changes", icon: "flask" },
  rate_limits: { item: "rate-limits", tab: "settings", icon: "rocket" },
  summaries: { item: "summaries", tab: "settings", icon: "list-ul" },
};

// The admin URLs Home's shortcuts open for this staff member.
export function homeShortcutUrls(user) {
  return Object.values(TABS)
    .filter(({ item, tab }) =>
      findAdminIaFeature(item, user)?.item.tabs?.some(({ id }) => id === tab)
    )
    .map(({ item, tab }) => `/admin/features/${item}/${tab}`);
}

// Spike: the row of pills under Home's search. Which ones is still open (PM
// post 409); each shows only to those who can use it.
export default class AdminHomeShortcuts extends Component {
  @service adminBackups;
  @service currentUser;
  @service modal;
  @service router;
  @service siteSettings;

  get shortcuts() {
    const urls = homeShortcutUrls(this.currentUser);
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
      this.siteSettings.enable_backups &&
        findAdminIaFeature("backups", this.currentUser) && {
          id: "backup",
          icon: "box-archive",
          action: this.backUp,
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

  // The backup's progress is on Backups' Logs tab.
  @action
  backUp() {
    this.modal.show(StartBackupModal, {
      model: {
        startBackup: (withUploads) => {
          this.router.transitionTo("/admin/features/backups/logs");
          return this.adminBackups.startBackup(withUploads);
        },
      },
    });
  }

  <template>
    <ul class="admin-home__shortcuts">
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
