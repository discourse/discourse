import { withPluginApi } from "discourse/lib/plugin-api";
import { waitForClosedKeyboard } from "discourse/lib/wait-for-keyboard";
import { i18n } from "discourse-i18n";
import AiComposerHelperMenu from "../components/ai-composer-helper-menu.gjs";
import ModalDiffModal from "../components/modal/diff-modal.gjs";
import ThumbnailSuggestion from "../components/modal/thumbnail-suggestions.gjs";
import AiTitleSuggestionsMenu from "../components/suggestion-menus/ai-title-suggestions-menu.gjs";
import { MIN_CHARACTER_COUNT } from "../lib/ai-helper-suggestions.js";
import { showComposerAiHelper } from "../lib/show-ai-helper.js";

function getSelectedOrFullText(toolbarEvent) {
  const composerContent = toolbarEvent?.getText?.();
  const selected = toolbarEvent?.selected?.value;

  if (selected && selected.length > 0) {
    return selected;
  }

  if (composerContent && composerContent.length > 0) {
    return composerContent;
  }

  return "";
}

function showNoContentToast(toasts) {
  return toasts.error({
    class: "ai-proofread-error-toast",
    duration: "short",
    data: {
      message: i18n("discourse_ai.ai_helper.no_content_error"),
    },
  });
}

function resolvePromptLabel(prompt, siteSettings) {
  if (prompt.name === "translate") {
    const locale = siteSettings.available_locales?.find(
      (l) => l.value === siteSettings.default_locale
    );
    if (locale?.name) {
      return i18n("discourse_ai.ai_helper.context_menu.translate_prompt", {
        language: locale.name,
      });
    }
  }

  return prompt.translated_name;
}

function initializeAiHelperTrigger(api) {
  api.onToolbarCreate((toolbar) => {
    const currentUser = api.getCurrentUser();
    const modal = api.container.lookup("service:modal");

    toolbar.addButton({
      id: "ai-helper-trigger",
      group: "extras",
      icon: "discourse-sparkles",
      title: "discourse_ai.ai_helper.context_menu.trigger",
      preventFocus: true,
      hideShortcutInTitle: true,
      shortcut: "ALT+P",
      shortcutAction: (toolbarEvent) => {
        if (toolbarEvent.getText().length === 0) {
          return showNoContentToast(api.container.lookup("service:toasts"));
        }

        const mode = currentUser?.ai_helper_prompts.find(
          (p) => p.name === "proofread"
        ).name;

        modal.show(ModalDiffModal, {
          model: {
            mode,
            selectedText: getSelectedOrFullText(toolbarEvent),
            toolbarEvent,
            showResultAsDiff: true,
          },
        });
      },
      condition: () =>
        showComposerAiHelper(
          api.container.lookup("service:composer").model,
          api.container.lookup("service:site-settings"),
          currentUser,
          "context_menu"
        ),
      sendAction: async (event) => {
        const capabilities = api.container.lookup("service:capabilities");
        const site = api.container.lookup("service:site");
        await waitForClosedKeyboard(capabilities, site);

        const menu = api.container.lookup("service:menu");
        menu.show(document.querySelector(".ai-helper-trigger"), {
          identifier: "ai-composer-helper-menu",
          component: AiComposerHelperMenu,
          modalForMobile: true,
          interactive: true,
          data: {
            toolbarEvent: event,
            selectedText: getSelectedOrFullText(event),
          },
        });
      },
    });
  });
}

function registerAiCommandCenterProvider(api) {
  api.registerCommandCenterProvider({
    id: "discourse-ai-composer",
    modes: ["default", "commands"],
    priority: 10,
    getItems(_query, context) {
      const {
        composer,
        composerToolbarEvent,
        currentUser,
        modal,
        siteSettings,
      } = context || {};

      if (
        !composer?.model?.viewOpenOrFullscreen ||
        !composerToolbarEvent ||
        !showComposerAiHelper(
          composer.model,
          siteSettings,
          currentUser,
          "context_menu"
        )
      ) {
        return [];
      }

      const canSuggestTitles =
        Boolean(
          siteSettings.ai_helper_enabled_features?.includes("suggestions")
        ) &&
        Boolean(composer.model?.canEditTitle) &&
        !composer.model?.disableTitleInput &&
        (composer.model?.reply?.length ?? 0) > MIN_CHARACTER_COUNT;

      const toasts = api.container.lookup("service:toasts");
      const menu = api.container.lookup("service:menu");

      return (currentUser.ai_helper_prompts || [])
        .filter((prompt) => {
          if (!prompt.location?.includes("composer")) {
            return false;
          }
          if (prompt.name === "custom_prompt") {
            return false;
          }
          if (prompt.name === "generate_titles" && !canSuggestTitles) {
            return false;
          }
          return true;
        })
        .map((prompt) => {
          const label = resolvePromptLabel(prompt, siteSettings);

          return {
            id: `discourse-ai:composer:${prompt.name}`,
            label,
            icon: prompt.icon || "discourse-sparkles",
            shortcut: prompt.name === "proofread" ? "mod+alt+p" : undefined,
            group: "composer",
            modes: ["default", "commands"],
            keywords: ["ai", "helper", prompt.name, label].filter(Boolean),
            perform: () => {
              if (prompt.name === "generate_titles") {
                const anchor =
                  document.querySelector(".ai-helper-trigger") ||
                  document.querySelector("#reply-title") ||
                  document.querySelector("#reply-control");
                if (!anchor) {
                  return;
                }
                return menu.show(anchor, {
                  identifier: "ai-title-suggester",
                  modalForMobile: true,
                  interactive: true,
                  component: AiTitleSuggestionsMenu,
                  data: { model: composer.model },
                });
              }

              const selectedText = getSelectedOrFullText(composerToolbarEvent);
              if (!selectedText) {
                return showNoContentToast(toasts);
              }

              if (prompt.name === "illustrate_post") {
                return modal.show(ThumbnailSuggestion, {
                  model: {
                    mode: prompt.name,
                    selectedText,
                  },
                });
              }

              const showResultAsDiff =
                prompt.prompt_type === "diff" &&
                prompt.name !== "markdown_table";

              return modal.show(ModalDiffModal, {
                model: {
                  mode: prompt.name,
                  selectedText,
                  toolbarEvent: composerToolbarEvent,
                  showResultAsDiff,
                },
              });
            },
          };
        });
    },
  });
}

export default {
  name: "discourse-ai-helper",

  initialize() {
    withPluginApi((api) => {
      initializeAiHelperTrigger(api);
      registerAiCommandCenterProvider(api);
    });
  },
};
