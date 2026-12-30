import { trackedArray } from "@ember/reactive/collections";
import { next } from "@ember/runloop";
import { service } from "@ember/service";
import { ADMIN_INVITE_DRAFT_KEY } from "discourse/components/modal/create-invite-with-roles";
import { homepageNavigationDestination } from "discourse/lib/homepage-router-overrides";
import { showCreateInviteModal } from "discourse/lib/invite-modal";
import Invite from "discourse/models/invite";
import DiscourseRoute from "discourse/routes/discourse";
import { i18n } from "discourse-i18n";

export default class extends DiscourseRoute {
  @service currentUser;
  @service dialog;
  @service router;
  @service sessionStore;
  @service siteSettings;

  async beforeModel(transition) {
    if (!this.currentUser) {
      transition.send("showLogin");
      return;
    }

    const confirmation =
      transition.to.queryParams.admin_invite_confirmation ??
      new URLSearchParams(window.location.search).get(
        "admin_invite_confirmation"
      );
    const draft = this.#takeAdminInviteDraft(confirmation);

    // when navigating from another ember route
    if (transition.from) {
      transition.abort();
      this.#openInviteModalIfAllowed(draft);
      return;
    }

    // when landing on the route from a full page load
    this.router
      .replaceWith(homepageNavigationDestination())
      .followRedirects()
      .then(() => this.#openInviteModalIfAllowed(draft));
  }

  #openInviteModalIfAllowed(draft) {
    next(() => {
      if (this.currentUser.can_invite_to_forum) {
        showCreateInviteModal(this, {
          model: {
            invites: trackedArray(),
            ...(draft && {
              adminInviteDraft: draft,
              defaultRole: "admin",
              invite: draft.invite.id ? Invite.create(draft.invite) : undefined,
            }),
          },
        });
      } else {
        this.dialog.alert(i18n("user.invited.cannot_invite_to_forum"));
      }
    });
  }

  #takeAdminInviteDraft(confirmation) {
    if (
      !confirmation ||
      !this.siteSettings.admin_confirm_admin_invite_improvements
    ) {
      return;
    }

    const draft = this.sessionStore.getObject(ADMIN_INVITE_DRAFT_KEY);
    if (
      draft?.userId === this.currentUser.id &&
      draft.data.admin_invite_confirmation === confirmation
    ) {
      this.sessionStore.remove(ADMIN_INVITE_DRAFT_KEY);
      return draft;
    }
  }
}
