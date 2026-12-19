import { service } from "@ember/service";
import { RouteException } from "discourse/controllers/exception";
import DiscourseRoute from "discourse/routes/discourse";

/**
 * Sends the user away from a page of the new admin navigation they can't
 * use: a URL the app has no route for while the admin_new_navigation upcoming
 * change is off, else the dashboard for non-admins (moderators too unless
 * `allowModerators`). Also for pages whose route extends today's route
 * instead of `AdminNewNavigationRoute`.
 *
 * @param {object} services - The route's `currentUser`, `router` and
 *   `siteSettings` services.
 * @param {object} transition - The transition to the page.
 * @param {boolean} allowModerators - Whether moderators may see the page.
 * @returns {object | undefined} The transition to the not-found page, if any.
 */
export function leaveNewNavigationPage(
  { currentUser, router, siteSettings },
  transition,
  allowModerators
) {
  if (!siteSettings.admin_new_navigation) {
    const url = transition.intent.url;
    if (url) {
      return router.transitionTo("unknown", url.replace(/^\//, ""));
    }
    throw new RouteException({ status: 404 });
  }
  if (!(currentUser?.admin || (allowModerators && currentUser?.moderator))) {
    router.replaceWith("admin.dashboard");
  }
}

// Pages of the new admin navigation. While the admin_new_navigation upcoming
// change is off for the user their URLs are handled like any URL the app has
// no route for. Admin-only unless a route allows moderators (who then see
// only what they can use).
export default class AdminNewNavigationRoute extends DiscourseRoute {
  @service currentUser;
  @service router;
  @service siteSettings;

  allowModerators = false;

  beforeModel(transition) {
    return leaveNewNavigationPage(
      {
        currentUser: this.currentUser,
        router: this.router,
        siteSettings: this.siteSettings,
      },
      transition,
      this.allowModerators
    );
  }
}
