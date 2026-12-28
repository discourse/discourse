import { getOwner } from "@ember/owner";
import { ajax } from "discourse/lib/ajax";

/**
 * Saves an anonymous user's intended action server-side (in a short-lived
 * signed cookie) and redirects them to login. After they authenticate, the
 * matching `AnonymousAction` handler runs against their account and the
 * cookie is cleared.
 *
 * Example:
 *
 *   if (!this.currentUser) {
 *     return deferAnonymousAction(this, "like_post", {
 *       post_id: this.args.post.id,
 *     });
 *   }
 */
export async function deferAnonymousAction(caller, type, params = {}) {
  const owner = getOwner(caller);
  const save = async () => {
    try {
      await ajax("/anonymous-action", {
        type: "POST",
        data: { type, params },
      });
    } catch {
      // A failed intent save must not prevent login.
    }
  };
  if (owner.lookup("service:discourse-connect-login-popup").start(save)) {
    return;
  }
  await save();
  owner.lookup("route:application").send("showLogin");
}
