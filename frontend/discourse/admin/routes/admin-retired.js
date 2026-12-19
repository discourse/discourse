import { service } from "@ember/service";
import { adminRedirectTarget } from "discourse/admin/lib/admin-redirects";
import UnknownRoute from "discourse/routes/unknown";

// Spike (U1): an admin URL no page answers. Today's URLs whose pages moved
// (detail pages now under their feature tab) follow the redirect map; any
// other is the usual not-found page.
export default class AdminRetiredRoute extends UnknownRoute {
  @service router;

  templateName = "unknown";

  beforeModel(transition) {
    const target = adminRedirectTarget(transition.intent?.url ?? "");
    if (target) {
      this.router.replaceWith(target);
    }
  }
}
