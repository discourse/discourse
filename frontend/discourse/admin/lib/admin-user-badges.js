import { trackedArray } from "@ember/reactive/collections";
import Badge from "discourse/models/badge";

/**
 * Sets up a user badges controller (`admin-user/badges`) for a user and the
 * badges granted to them, then loads the badges that can be granted.
 *
 * @param {object} controller - The user badges controller.
 * @param {object} user - The admin user.
 * @param {Array} userBadges - The user's badges.
 */
export async function setupUserBadges(controller, user, userBadges) {
  controller.setProperties({ user, model: trackedArray(userBadges) });

  controller.loading = true;
  try {
    const badges = await Badge.findAll();
    controller.setProperties({ badges, expandedBadges: [] });
    if (badges.length > 0) {
      let grantableBadges = controller.availableBadges;
      if (grantableBadges.length > 0) {
        controller.selectedBadgeId = grantableBadges[0].id;
      }
    }
  } finally {
    controller.loading = false;
  }
}
