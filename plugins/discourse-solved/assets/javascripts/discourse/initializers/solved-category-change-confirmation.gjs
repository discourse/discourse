import { helperContext } from "discourse/lib/helpers";
import { withPluginApi } from "discourse/lib/plugin-api";
import Category from "discourse/models/category";
import { i18n } from "discourse-i18n";
import SolvedRemovalConfirmationModal from "../components/modal/solved-removal-confirmation.gjs";

const STORAGE_KEY = "discourse-solved-hide-category-change-confirmation";

function solvedEnabled(categoryId, tags) {
  const siteSettings = helperContext().siteSettings;

  if (
    siteSettings.allow_solved_on_all_topics ||
    Category.findById(categoryId)?.custom_fields?.enable_accepted_answers ===
      "true"
  ) {
    return true;
  }

  const solvedTags = siteSettings.enable_solved_tags.split("|").filter(Boolean);

  return (tags || []).some((t) => solvedTags.includes(t.name));
}

function countLosingSolutions(topics, newCategoryId) {
  return topics.filter(
    (topic) =>
      topic.has_accepted_answer &&
      solvedEnabled(topic.category_id, topic.tags) &&
      !solvedEnabled(newCategoryId, topic.tags)
  ).length;
}

function confirmationHidden() {
  return localStorage.getItem(STORAGE_KEY) === "true";
}

export default {
  name: "solved-category-change-confirmation",

  initialize() {
    withPluginApi((api) => {
      api.registerBehaviorTransformer(
        "topic-controller:finished-editing",
        async ({ next, context }) => {
          const modal = api.container.lookup("service:modal");
          const props = context.buffered;
          const model = context.model;
          let solvedStateChanged = false;

          if ("category_id" in props || "tags" in props) {
            const oldCategoryId = model.category_id;
            const newCategoryId = props.category_id ?? oldCategoryId;
            const oldTags = model.tags;
            const newTags = props.tags ?? oldTags;

            const oldAllowed = solvedEnabled(oldCategoryId, oldTags);
            const newAllowed = solvedEnabled(newCategoryId, newTags);

            solvedStateChanged = oldAllowed !== newAllowed;

            if (
              model.accepted_answers?.length > 0 &&
              oldAllowed &&
              !newAllowed
            ) {
              if (!confirmationHidden()) {
                const result = await modal.show(SolvedRemovalConfirmationModal);

                if (!result?.confirmed) {
                  return;
                }

                if (result.dontShowAgain) {
                  localStorage.setItem(STORAGE_KEY, "true");
                }
              }
            }
          }

          await next();

          if (solvedStateChanged) {
            model.postStream.refresh({ forceLoad: true });
          }
        }
      );

      api.registerBehaviorTransformer(
        "bulk-topic-actions:perform-action",
        async ({ next, context }) => {
          const count =
            context.action === "update-category"
              ? countLosingSolutions(context.topics, context.categoryId)
              : 0;

          if (count === 0 || confirmationHidden()) {
            return next();
          }

          const confirmed = await api.container
            .lookup("service:dialog")
            .confirm({
              class: "solved-bulk-removal-confirmation-dialog",
              title: i18n("solved.confirm_bulk_solved_removal_title"),
              message: i18n("solved.confirm_bulk_solved_removal", { count }),
              confirmButtonLabel: "solved.confirm_solved_removal_confirm",
            });

          if (confirmed) {
            return next();
          }
        }
      );
    });
  },
};
