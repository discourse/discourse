import { schedule } from "@ember/runloop";
import getURL from "discourse/lib/get-url";
import { withPluginApi } from "discourse/lib/plugin-api";
import DiscourseURL, { searchParamsFromPath } from "discourse/lib/url";
import { ID_CONSTRAINT } from "discourse/models/topic";
import { i18n } from "discourse-i18n";
import ComposerSidebarPlacement from "../components/composer-sidebar-placement.gjs";
import DocCategoryIndexSettings from "../components/doc-category-index-settings.gjs";
import DocCategorySettingsForm from "../components/doc-category-settings-form.gjs";
import DocSimpleModeToggle from "../components/doc-simple-mode-toggle.gjs";
import DocUpdatedHeaderCell from "../components/doc-updated-header-cell.gjs";
import { preparePlacement } from "../lib/composer-placement.js";
import DocCategorySidebarPanel from "../lib/doc-category-sidebar-panel.js";
import {
  attachNewPostInterceptor,
  collapseStream,
  getState,
  inDocSimpleMode,
} from "../lib/simple-mode.js";
import { SIDEBAR_DOCS_PANEL } from "../services/doc-category-sidebar.js";

function localHomepageUrl(homepage, router, params, anchor) {
  // Ember can drop query parameters the destination route doesn't declare.
  if (!homepage || params.size || homepage.includes("?")) {
    return;
  }

  const target = URL.parse(getURL(homepage), window.location.origin);
  if (
    target?.origin !== window.location.origin ||
    !target.pathname.startsWith(router.rootURL)
  ) {
    return;
  }

  const route = router.recognize(target.pathname);
  if (route && route.name !== "unknown") {
    if (anchor) {
      target.hash = anchor;
    }
    return target.href;
  }
}

export default {
  name: "documentation",
  initialize(container) {
    const docSidebar = container.lookup("service:doc-category-sidebar");
    const siteSettings = container.lookup("service:site-settings");

    withPluginApi((api) => {
      api.renderInOutlet(
        "edit-category-type-settings",
        DocCategoryIndexSettings
      );
      api.addSidebarPanel(DocCategorySidebarPanel);
      api.registerValueTransformer("sidebar-panel", ({ value }) =>
        docSidebar.editorPreview?.sections ? SIDEBAR_DOCS_PANEL : value
      );

      if (!siteSettings.documentation_enabled) {
        return;
      }

      const docsPath = container.lookup("service:site").docs_legacy_path;
      if (docsPath) {
        // Match site-specific paths after Ember's navigation guards run.
        const legacyPaths = new Set([`/${docsPath}`, "/knowledge-explorer"]);
        api.modifyClass(
          "route:unknown",
          (Superclass) =>
            class extends Superclass {
              async beforeModel(transition) {
                const url = transition.intent.url;
                const path = url?.split(/[?#]/, 1)[0].replace(/\/$/, "");
                if (!transition.from || !legacyPaths.has(path)) {
                  return super.beforeModel(...arguments);
                }

                const anchor = transition._discourse_anchor;
                const hash = anchor ? `#${anchor}` : "";
                transition.abort();

                const params = searchParamsFromPath(url);
                const topicId = params.get("topic");
                params.delete("topic");
                if (ID_CONSTRAINT.test(topicId)) {
                  const query = params.size ? `?${params}` : "";
                  DiscourseURL.routeTo(`/t/topic/${topicId}${query}${hash}`);
                  return;
                }

                const homepage =
                  !topicId &&
                  localHomepageUrl(
                    siteSettings.documentation_homepage,
                    this.router,
                    params,
                    anchor
                  );
                if (homepage) {
                  DiscourseURL.routeTo(homepage);
                  return;
                }

                const { model, hasFormTemplate } = container.lookup("service:composer");
                // Drafts omit form answers, and anyDirty skips translated titles.
                if (
                  hasFormTemplate ||
                  (model && !model.canSaveDraft && (model.anyDirty || model.titleDirty))
                ) {
                  const dialog = container.lookup("service:dialog");
                  const confirmed = await dialog.deleteConfirm({
                    message: i18n("post.cancel_composer.confirm_edit"),
                    confirmButtonLabel: "post.cancel_composer.discard_edit",
                  });
                  if (!confirmed) {
                    return;
                  }
                }

                DiscourseURL.redirectTo(`${url}${hash}`);
              }
            }
        );
      }

      const currentUser = api.getCurrentUser();
      if (currentUser?.admin) {
        api.setAdminPluginIcon("documentation", "folder");
        api.renderInOutlet(
          "after-title-and-category",
          ComposerSidebarPlacement
        );
        api.addModelField("composer", "docSidebarChoice");
        api.serializeToDraft("docSidebarChoice");
        api.serializeOnUpdate(
          "doc_sidebar_placement",
          "docSidebarEditPlacement"
        );
        api.serializeOnCreate("doc_sidebar_section_id", "docSidebarSectionId");
        api.serializeOnCreate(
          "doc_sidebar_new_section",
          "docSidebarNewSection"
        );
        api.composerBeforeSave(function () {
          return this._super(...arguments).then(() =>
            preparePlacement(this, container)
          );
        });
        api.onAppEvent("topic:created", (_post, composer) =>
          composer.set("docSidebarChoice", null)
        );
      }
      api.registerOnBeforeCategoryTypesChange(
        async ({ nextTypes, previousTypes, category, form }) => {
          if (
            !api.getCurrentUser()?.admin ||
            !category.id ||
            category.categoryTypes?.documentation ||
            category.doc_index_topic_id > 0 ||
            !category.topic_count
          ) {
            return true;
          }
          const includesDocs = (types) =>
            types.some((type) => type.id === "documentation");
          if (includesDocs(nextTypes) !== includesDocs(previousTypes)) {
            const addTopics =
              includesDocs(nextTypes) &&
              (await container.lookup("service:dialog").confirm({
                message: i18n("documentation.setup.include_topics"),
                confirmButtonLabel: "documentation.setup.add_all",
                cancelButtonLabel: "documentation.setup.later",
              }));
            await form.set(
              "category_type_settings.doc_include_topics",
              !!addTopics
            );
          }
          return true;
        }
      );
      api.registerCategorySaveProperty("doc_index_topic_id");
      api.registerCategorySaveProperty("doc_index_revision");
      api.registerCategorySaveProperty("doc_index_sections");
      api.renderInOutlet("category-custom-settings", DocCategorySettingsForm);

      api.registerBehaviorTransformer(
        "post-stream-update-from-json",
        ({ next, context }) => {
          next();

          const { postStream } = context;
          if (!inDocSimpleMode(siteSettings, postStream.topic?.category)) {
            return;
          }

          attachNewPostInterceptor(postStream);
          const state = getState(postStream);

          if (state.expanded === undefined) {
            const enteredOnReply =
              postStream.loadingNearPost != null &&
              postStream.loadingNearPost > 1;
            state.expanded = enteredOnReply;
          }

          if (!state.expanded) {
            collapseStream(postStream);
          }
        }
      );

      api.registerValueTransformer(
        "topic-list-columns",
        ({ value: columns, context }) => {
          if (!inDocSimpleMode(siteSettings, context.category)) {
            return columns;
          }
          columns.delete("posters");
          columns.delete("replies");
          columns.delete("views");
          columns.replace("activity", { header: DocUpdatedHeaderCell });
          return columns;
        }
      );

      api.registerValueTransformer(
        "topic-list-class",
        ({ value: classes, context }) => {
          if (!inDocSimpleMode(siteSettings, context.category)) {
            return classes;
          }
          classes.push("doc-simple-mode");
          return classes;
        }
      );

      api.registerValueTransformer(
        "more-topics-tabs",
        ({ value: tabs, context }) => {
          if (!inDocSimpleMode(siteSettings, context.topic?.category)) {
            return tabs;
          }
          return tabs.filter((tab) => tab.id !== "suggested-topics");
        }
      );

      // A new reply can be several posts beyond the collapsed stream's last loaded post.
      api.onAppEvent("post:created", async (post) => {
        const postStream =
          post.topic?.postStream ??
          container.lookup("controller:topic")?.model?.postStream;
        if (
          !postStream ||
          !inDocSimpleMode(siteSettings, postStream.topic?.category)
        ) {
          return;
        }

        const state = getState(postStream);
        if (state.expanded === false) {
          const index = postStream.posts.indexOf(post);
          const previousPost = index > 0 ? postStream.posts[index - 1] : null;
          const hasGap =
            previousPost && post.post_number > previousPost.post_number + 1;

          state.hiddenIds = [];
          state.hiddenCount = 0;
          state.expanded = true;

          if (hasGap) {
            await postStream.refresh({
              nearPost: post.post_number,
              forceLoad: true,
            });
          }
        }

        schedule("afterRender", () => {
          DiscourseURL.jumpToPost(post.post_number, { jumpEnd: true });
        });
      });

      api.renderAfterWrapperOutlet("post-links", DocSimpleModeToggle);
    });
  },
};
