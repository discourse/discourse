import { service } from "@ember/service";
import { apiInitializer } from "discourse/lib/api";
import getURL from "discourse/lib/get-url";
import DiscourseURL, { searchParamsFromPath } from "discourse/lib/url";
import { ID_CONSTRAINT } from "discourse/models/topic";
import { i18n } from "discourse-i18n";

function localDestination(router, homepage, url, anchor) {
  const params = searchParamsFromPath(url);
  const topicId = params.get("topic");
  params.delete("topic");

  const path = topicId ? `/t/topic/${topicId}` : homepage?.trim();
  if (!path || (topicId && !ID_CONSTRAINT.test(topicId))) {
    return new URL(getURL("/404"), window.location.origin);
  }

  const target = URL.parse(getURL(path), window.location.origin);
  if (
    target?.origin !== window.location.origin ||
    !target.pathname.startsWith(router.rootURL)
  ) {
    return;
  }

  const route = router.recognize(target.pathname);
  if (!route || route.name === "unknown") {
    return;
  }

  for (const [key, value] of params) {
    target.searchParams.append(key, value);
  }
  if (anchor) {
    target.hash = anchor;
  }
  return target;
}

export default apiInitializer((api) => {
  const siteSettings = api.container.lookup("service:site-settings");
  const docsPath = api.container.lookup("service:site").docs_legacy_path;
  if (!siteSettings.documentation_enabled || !docsPath) {
    return;
  }

  // Static route maps cannot declare a site-specific path. Match it after navigation guards run.
  const legacyPaths = new Set([`/${docsPath}`, "/knowledge-explorer"]);
  api.modifyClass(
    "route:unknown",
    (Superclass) =>
      class extends Superclass {
        @service composer;
        @service dialog;

        async beforeModel(transition) {
          const url = transition.intent.url;
          const path = url?.split(/[?#]/, 1)[0].replace(/\/$/, "");
          if (!transition.from || !legacyPaths.has(path)) {
            return super.beforeModel(...arguments);
          }

          const anchor = transition._discourse_anchor;
          transition.abort();

          const target = localDestination(
            this.router,
            siteSettings.documentation_homepage,
            url,
            anchor
          );
          if (target) {
            await DiscourseURL.routeTo(target.href);
            // Ember drops undeclared query parameters. Don't overwrite a redirect.
            if (target.search) {
              const { pathname, search, hash } = target;
              DiscourseURL.replaceState(pathname + search + hash, {
                shouldReplace: () => window.location.pathname === pathname,
              });
            }
            return;
          }

          const { model, hasFormTemplate } = this.composer;
          // Drafts omit form answers, and anyDirty skips translated titles.
          if (hasFormTemplate || model?.anyDirty || model?.titleDirty) {
            const confirmed = await this.dialog.deleteConfirm({
              message: i18n("post.cancel_composer.confirm_edit"),
              confirmButtonLabel: "post.cancel_composer.discard_edit",
            });
            if (!confirmed) {
              return;
            }
          }

          DiscourseURL.redirectTo(anchor ? `${url}#${anchor}` : url);
        }
      }
  );
});
