import { service } from "@ember/service";
import resolvePermalink from "discourse/lib/permalink-check";
import { rewritePath } from "discourse/lib/url";
import DiscourseRoute from "discourse/routes/discourse";

export default class UnknownRoute extends DiscourseRoute {
  @service router;

  async model(params, transition) {
    // A route handing its URL over here transitions by name
    const path = transition.intent.url ?? (params.path && `/${params.path}`);

    if (!this.currentUser && this.siteSettings.login_required) {
      return;
    }

    const rewrittenPath = path && rewritePath(path);
    if (rewrittenPath !== path) {
      this.router.transitionTo(rewrittenPath);
      return;
    }

    const result = await resolvePermalink(path, transition, this.router);
    // 404 body HTML, unless the permalink redirect already took over
    return result.type === "redirect" ? "" : result.html;
  }
}
