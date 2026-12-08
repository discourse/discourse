import { waitForPromise } from "@ember/test-waiters";
import getURL from "discourse/lib/get-url";
import { withPluginApi } from "discourse/lib/plugin-api";
import { i18n } from "discourse-i18n";
import AiBotDockedComposerOutlet from "../components/ai-bot-docked-composer-outlet.gjs";
import AiBotHeaderIcon from "../components/ai-bot-header-icon.gjs";
import AiChatModelLabel from "../components/ai-chat-model-label.gjs";
import AiAgentFlair from "../components/post/ai-agent-flair.gjs";
import AiCancelStreaming from "../components/post/meta-data/ai-cancel-streaming.gjs";
import AiCancelStreamingButton from "../components/post-menu/ai-cancel-streaming-button.gjs";
import AiDebugButton from "../components/post-menu/ai-debug-button.gjs";
import AiRetryStreamingButton from "../components/post-menu/ai-retry-streaming-button.gjs";
import AiShareButton from "../components/post-menu/ai-share-button.gjs";
import { agentForUser, isPostFromAiBot } from "../lib/ai-bot-helper.js";
import {
  cleanupStreamingData,
  streamPostText,
} from "../lib/ai-streamer/progress-handlers.js";

function focusDockedComposer() {
  requestAnimationFrame(() => {
    document.querySelector(".ai-bot-docked-composer .d-editor-input")?.focus();
  });
}

function lookupStreamingState(api) {
  // Guarded because the container may be destroyed by the time the
  // topic controller's unsubscribe hook runs (particularly during
  // test tear-down of acceptance suites).
  try {
    return api.container.lookup("service:ai-bot-streaming-state");
  } catch {
    return null;
  }
}

let allowDebug = false;

function attachHeaderIcon(api) {
  api.headerIcons.add("ai", AiBotHeaderIcon);
}

function initializeAIBotReplies(api) {
  const siteSettings = api.container.lookup("service:site-settings");
  const appEvents = api.container.lookup("service:app-events");

  function scrollUserPostToTopWhenReady(userPostNumber) {
    let cancelled = false;
    const cancel = () => {
      cancelled = true;
      appEvents.off("page:changed", cancel);
    };
    appEvents.on("page:changed", cancel);

    let attempts = 0;
    function tryScroll() {
      if (cancelled) {
        return;
      }
      const el = document.querySelector(`#post_${userPostNumber}`);
      if (el) {
        appEvents.off("page:changed", cancel);
        const top = el.getBoundingClientRect().top + window.scrollY - 10;
        window.scrollTo({ top: Math.max(0, top) });
      } else if (++attempts < 60) {
        requestAnimationFrame(tryScroll);
      } else {
        appEvents.off("page:changed", cancel);
      }
    }
    requestAnimationFrame(tryScroll);
  }

  initializePauseButton(api);

  api.registerValueTransformer(
    "user-card-avatar-link",
    ({ value, context: { currentUser, topic, post, user } }) => {
      if (!currentUser?.admin || !topic?.isPrivateMessage) {
        return value;
      }

      const agentIds = user.ai_agent_ids ?? [];
      const replyAgentId = post?.user_id === user.id ? post.ai_agent_id : null;
      let agentId = replyAgentId ?? topic.ai_agent_id;
      if (!agentIds.includes(agentId)) {
        agentId = !replyAgentId && agentIds.length === 1 ? agentIds[0] : null;
      }
      if (!agentId) {
        return value;
      }

      return {
        href: getURL(`/admin/plugins/discourse-ai/ai-agents/${agentId}/edit`),
        label: i18n("discourse_ai.ai_agent.edit_agent"),
      };
    }
  );

  api.renderInOutlet("topic-area-bottom", AiBotDockedComposerOutlet);

  // Loads the bot PM UI before the topic renders, so it does not pop in.
  api.modifyClass(
    "route:topic.from-params",
    (Superclass) =>
      class extends Superclass {
        afterModel() {
          const result = super.afterModel(...arguments);

          if (!this.modelFor("topic")?.is_bot_pm) {
            return result;
          }

          if (!siteSettings.ai_bot_enable_docked_composer) {
            waitForPromise(
              import("../components/ai-agent-llm-selector.gjs")
            ).catch(() => {});
          }

          return Promise.all([
            result,
            waitForPromise(
              import("../components/ai-bot-docked-composer.gjs")
            ).catch(() => {}),
          ]);
        }
      }
  );

  // Suppress MoreTopics tabs (Related Messages / Suggested) entirely on
  // bot PMs. Relying on CSS `display: none` on `.more-topics__container`
  // was racey during back-to-forum navigation: the body class could lag
  // the DOM teardown and leave the tabs briefly visible on the next
  // route. Returning an empty tabs array instead keeps the component
  // rendering nothing regardless of transition timing.
  api.registerValueTransformer("more-topics-tabs", ({ value, context }) => {
    if (
      siteSettings.ai_bot_enable_docked_composer &&
      context?.topic?.is_bot_pm
    ) {
      return [];
    }
    return value;
  });

  api.modifyClass("controller:topic", {
    pluginId: "discourse-ai",

    onAIBotStreamedReply: function (data) {
      if (!this.model?.postStream) {
        return;
      }

      const streamingState = lookupStreamingState(api);
      const topicId = this.model.id;

      if (data?.noop) {
        return;
      }

      if (data?.done) {
        streamingState?.markFinishedAfterRender(topicId, data?.post_id);
        if (siteSettings.ai_bot_enable_docked_composer) {
          appEvents.trigger("discourse-ai:bot-reply-finished", {
            topicId,
            postId: data?.post_id,
          });
        }
      } else {
        const isNewStream = !streamingState?.isStreamingForTopic(topicId);
        streamingState?.markStarted(topicId, data?.post_id);
        if (isNewStream && siteSettings.ai_bot_enable_docked_composer) {
          appEvents.trigger("discourse-ai:bot-reply-started", {
            topicId,
            postId: data?.post_id,
          });
        }
      }

      streamPostText(this.model.postStream, data);
    },
    subscribe: function () {
      this._super();

      if (
        this.model.isPrivateMessage &&
        this.model.details.allowed_users &&
        this.model.details.allowed_users.some(agentForUser)
      ) {
        // -2 replays only the last message before listening for new ones.
        // A completed stream always ends with done:true as its final message,
        // so replaying just the last event is enough to resume an in-progress
        // stream AND avoids the stale-state bug where replaying an earlier
        // chunk calls markStarted right before the done message, leaving the
        // MutationObserver waiting for a .streaming class that never gets
        // removed (because streamPostText has nothing left to stream).
        this.messageBus.subscribe(
          `discourse-ai/ai-bot/topic/${this.model.id}`,
          this.onAIBotStreamedReply.bind(this),
          -2
        );
      }
    },
    unsubscribe: function () {
      // we may have infected post stream so lets clean it up
      if (this.model?.postStream) {
        cleanupStreamingData(this.model.postStream);
      }

      if (this.model?.id) {
        // Guarded lookup: the container can be destroyed before
        // `unsubscribe` runs (teardown during test owner destruction),
        // in which case there's nothing to mark finished anyway.
        const streamingState = lookupStreamingState(api);
        streamingState?.markFinished(this.model.id);
      }

      this.messageBus.unsubscribe("discourse-ai/ai-bot/topic/*");
      this._super();
    },
  });

  api.onAppEvent("discourse-ai:post-submitted", ({ userPostNumber }) => {
    if (siteSettings.ai_bot_enable_docked_composer) {
      scrollUserPostToTopWhenReady(userPostNumber);
    }
  });

  // When a user triggers a reply on a bot PM (via the `r` shortcut, the
  // reply button, or a quote), focus the docked composer. The floating
  // composer still opens internally but is hidden by CSS; quote text it
  // receives is relayed to the docked composer via `composer:insert-block`
  // which our DEditor subscribes to.
  api.onAppEvent("page:compose-reply", (topic) => {
    if (siteSettings.ai_bot_enable_docked_composer && topic?.is_bot_pm) {
      focusDockedComposer();
    }
  });
}

function initializeAgentDecorator(api) {
  api.renderInOutlet("post-meta-data-poster-name", AiAgentFlair);
}

function initializePauseButton(api) {
  // Add cancel streaming button to post-menu (bottom of post) - hidden by CSS, kept for compatibility
  api.registerValueTransformer(
    "post-menu-buttons",
    ({ value: dag, context: { post, firstButtonKey } }) => {
      if (isPostFromAiBot(post, api.getCurrentUser())) {
        dag.add("ai-cancel-gpt", AiCancelStreamingButton, {
          before: firstButtonKey,
          after: ["ai-share", "ai-debug"],
        });
      }
    }
  );

  // Add cancel streaming to post-infos (top of post, where date is shown)
  api.registerValueTransformer(
    "post-meta-data-infos",
    ({ value: dag, context: { post, metaDataInfoKeys } }) => {
      if (agentForUser(post.user)) {
        dag.add("ai-cancel-streaming", AiCancelStreaming, {
          before: metaDataInfoKeys.DATE,
        });
      }
    }
  );
}

function initializeRetryButton(api) {
  api.registerValueTransformer(
    "post-menu-buttons",
    ({ value: dag, context: { post, firstButtonKey } }) => {
      const agent = agentForUser(post.user);
      if (agent && !agent.external_bot) {
        dag.add("ai-retry", AiRetryStreamingButton, {
          before: firstButtonKey,
          after: ["ai-cancel-gpt", "ai-share", "ai-debug"],
        });
      }
    }
  );
}

function initializeDebugButton(api) {
  const currentUser = api.getCurrentUser();
  if (!currentUser || !currentUser.ai_enabled_agents || !allowDebug) {
    return;
  }

  api.registerValueTransformer(
    "post-menu-buttons",
    ({ value: dag, context: { post, firstButtonKey } }) => {
      if (post.topic?.archetype === "private_message") {
        dag.add("ai-debug", AiDebugButton, {
          before: firstButtonKey,
          after: "ai-share",
        });
      }
    }
  );
}

function initializeShareButton(api) {
  const currentUser = api.getCurrentUser();
  if (!currentUser || !currentUser.ai_enabled_agents) {
    return;
  }

  api.registerValueTransformer(
    "post-menu-buttons",
    ({ value: dag, context: { post, firstButtonKey } }) => {
      if (post.topic?.archetype === "private_message") {
        dag.add("ai-share", AiShareButton, {
          before: firstButtonKey,
        });
      }
    }
  );
}

function initializeFooterButtonsVisibility(api) {
  const siteSettings = api.container.lookup("service:site-settings");

  api.registerValueTransformer(
    "topic-show-footer-buttons",
    ({ value, context: { topic } }) => {
      // On AI bot PMs the docked composer replaces the topic footer, so its
      // buttons (reply, admin wrench, etc.) are redundant — skip rendering it.
      if (siteSettings.ai_bot_enable_docked_composer && topic?.is_bot_pm) {
        return false;
      }
      return value;
    }
  );
}

export default {
  name: "discourse-ai-bot-replies",

  initialize(container) {
    const user = container.lookup("service:current-user");

    withPluginApi((api) => {
      initializeAgentDecorator(api);

      if (!user?.ai_enabled_agents) {
        return;
      }

      allowDebug = user.can_debug_ai_bot_conversations;
      api.serializeOnCreate("ai_agent_id", "aiAgentId");
      api.serializeOnCreate("ai_llm_model_id", "aiLlmModelId");
      attachHeaderIcon(api);
      initializeAIBotReplies(api);
      api.renderInOutlet("chat-message-after", AiChatModelLabel);
      initializeDebugButton(api, container);
      initializeShareButton(api, container);
      initializeFooterButtonsVisibility(api);
      initializeRetryButton(api);
    });
  },
};
