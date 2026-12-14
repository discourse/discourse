import { lookup } from "discourse/lib/service";
import { getOwner } from "@ember/owner";
import ModalService from "discourse/services/modal";
import SiteSettingsService from "discourse/services/site-settings";

/**
 * Opens the invite creation modal, selecting the redesigned role-based
 * variant when the `enable_invite_modal_with_roles` upcoming change is enabled.
 *
 * @param {object} context - any owned object (component, route, controller)
 * @param {{ model?: { invites?: import("discourse/models/invite").default[], editing?: boolean, invite?: import("discourse/models/invite").default, groupIds?: number[], inviteToTopic?: boolean, topics?: import("discourse/models/topic").default[], topicId?: number, topicTitle?: string, defaultRole?: string } }} [opts] - options forwarded to `modal.show`, e.g. `{ model }`
 * @returns {Promise<unknown>} the modal promise from `modal.show`
 */
export function showCreateInviteModal(context, opts = {}) {
  const owner = getOwner(context);
  const modal = lookup(owner, ModalService);
  const siteSettings = lookup(owner, SiteSettingsService);

  const component = siteSettings.enable_invite_modal_with_roles
    ? () => import("discourse/components/modal/create-invite-with-roles")
    : () => import("discourse/components/modal/create-invite");

  return modal.show(component, opts);
}
