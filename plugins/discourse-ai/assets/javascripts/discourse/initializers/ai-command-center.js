import { ajax } from "discourse/lib/ajax";
import getURL from "discourse/lib/get-url";
import { withPluginApi } from "discourse/lib/plugin-api";
import { slugify } from "discourse/lib/utilities";
import { i18n } from "discourse-i18n";
<<<<<<< HEAD
import AiSummaryModal from "../components/modal/ai-summary-modal.gjs";
=======
import AiCommandCenterDiscovery from "../components/ai-command-center-discovery.gjs";
>>>>>>> origin/main
import { storeConversationDraft } from "../lib/ai-bot-conversation-draft.js";
import { hasAvailableConversationAgent } from "../lib/ai-bot-helper.js";

function canUseAskAi(context) {
  const { currentUser, siteSettings } = context || {};
  return Boolean(
    siteSettings?.ai_ask_ai_enabled &&
    siteSettings?.ai_ask_ai_agent &&
    currentUser?.can_use_ask_ai
  );
}

function agentQueryParam(agents, name) {
  const slug = name && slugify(name);
  const shared = agents.filter((agent) => slugify(agent.name) === slug);
  return (shared.length < 2 && slug) || name || null;
}

function getEligibleAgents(currentUser) {
  const hasModels = Boolean(currentUser?.ai_available_llm_models?.length);
  return (currentUser?.ai_enabled_agents || []).filter(
    (agent) =>
      agent.allow_personal_messages &&
      agent.username &&
      (agent.external_bot || agent.has_default_llm || hasModels)
  );
}

function mapConversationToItem(topic, prioritized = false) {
  if (!topic?.id) {
    return null;
  }

  const label = topic.title || i18n("discourse_ai.ai_bot.default_pm_prefix");
  return {
    id: `discourse-ai:conversation:${topic.id}`,
    label,
    subtitle: topic.ai_conversation_starred
      ? i18n("discourse_ai.ai_bot.conversations.starred")
      : i18n("discourse_ai.command_center.conversation_subtitle"),
    icon: topic.ai_conversation_starred ? "star" : "comment",
    url: getURL(`/t/${topic.slug || "-"}/${topic.id}`),
    group: "ai",
    groupLabel: i18n("discourse_ai.command_center.group"),
    modes: ["default"],
    ...(prioritized ? { prioritized: true } : {}),
    keywords: ["ai", "conversation", "bot", label].filter(Boolean),
  };
}

function isAiContext(context) {
  return (
    context.routeName === "discourse-ai-bot-conversations" ||
    Boolean(context.topic?.is_bot_pm)
  );
}

async function fetchAiConversations(context, signal) {
  const { awaitAbortable, sessionCache } = context;
  if (sessionCache?.has("aiConversations")) {
    return sessionCache.get("aiConversations");
  }

  let response;
  try {
    response = await awaitAbortable(
      ajax("/discourse-ai/ai-bot/conversations.json", {
        data: { page: 0, per_page: 40 },
      }),
      signal
    );
  } catch {
    return [];
  }

  if (signal?.aborted || !response) {
    return [];
  }

  const seen = new Set();
  const list = [
    ...(response.starred_conversations || []),
    ...(response.conversations || []),
  ].filter((topic) => {
    if (!topic?.id || seen.has(topic.id)) {
      return false;
    }
    seen.add(topic.id);
    return true;
  });

  sessionCache?.set("aiConversations", list);
  return list;
}

export default {
  name: "discourse-ai-command-center",

  initialize(owner) {
    if (!owner.lookup("service:site-settings").discourse_ai_enabled) {
      return;
    }

    withPluginApi((api) => {
      const appEvents = owner.lookup("service:app-events");
      const router = owner.lookup("service:router");
      const sessionStore = owner.lookup("service:session-store");

      api.registerCommandCenterProvider({
        id: "discourse-ai-bot",
        modes: ["default", "commands"],
        priority: 9,

        getItems(_query, context) {
          const { currentUser, scope, siteSettings } = context;
          if (
            !siteSettings?.ai_bot_enabled ||
            !hasAvailableConversationAgent(currentUser)
          ) {
            return [];
          }

          const prioritized = isAiContext(context);
          const groupLabel = i18n("discourse_ai.command_center.group");
          const items = [
            {
              id: "discourse-ai:new-conversation",
              label: i18n("discourse_ai.command_center.new_conversation"),
              icon: "discourse-sparkles",
              url: getURL("/discourse-ai/ai-bot/conversations"),
              group: "ai",
              groupLabel,
              modes: ["default", "commands"],
              prioritized,
              keywords: ["ai", "bot", "new", "chat", "conversation", "ask"],
              perform: () =>
                router.transitionTo("discourse-ai-bot-conversations", {
                  queryParams: { agent: null },
                }),
            },
          ];

          const eligibleAgents = getEligibleAgents(currentUser);
          if (eligibleAgents.length > 1) {
            items.push({
              id: "discourse-ai:new-conversation-with-agent",
              label: i18n(
                "discourse_ai.command_center.new_conversation_with_agent"
              ),
              icon: "robot",
              group: "ai",
              groupLabel,
              modes: ["default", "commands"],
              prioritized,
              keywords: [
                "ai",
                "agent",
                "persona",
                "bot",
                "new",
                "conversation",
              ],
              children: eligibleAgents.map((agent) => ({
                id: `discourse-ai:agent:${agent.id}`,
                label: agent.name,
                subtitle: agent.description || undefined,
                icon: "robot",
                keywords: [agent.name, agent.description].filter(Boolean),
                perform: () =>
                  router.transitionTo("discourse-ai-bot-conversations", {
                    queryParams: {
                      agent: agentQueryParam(eligibleAgents, agent.name),
                    },
                  }),
              })),
            });
          }

          if (!scope) {
            const sidebarManager = owner.lookup(
              "service:ai-conversations-sidebar-manager"
            );
            for (const conversation of sidebarManager?.topics || []) {
              const item = mapConversationToItem(conversation, prioritized);
              if (item) {
                items.push(item);
              }
            }
          }

          return items;
        },
      });

      api.registerCommandCenterProvider({
        id: "discourse-ai-conversations-search",
        async: true,
        modes: ["default"],
        priority: 28,

        async getItems(query, context, signal) {
          const { currentUser, siteSettings } = context;
          const askAiEnabled = canUseAskAi(context);
          const botEnabled = Boolean(
            siteSettings?.ai_bot_enabled &&
            hasAvailableConversationAgent(currentUser)
          );
          if (!askAiEnabled && !botEnabled) {
            return [];
          }

          const cleanTerm = (query || "").trim();
          if (!cleanTerm) {
            return [];
          }

          const items = [];
          if (botEnabled) {
            const prioritized = isAiContext(context);
            const conversations = await fetchAiConversations(context, signal);
            if (signal?.aborted) {
              return [];
            }

            for (const conversation of conversations) {
              const item = mapConversationToItem(conversation, prioritized);
              if (item && context.scoreCommandItem(item, cleanTerm)) {
                items.push(item);
              }
              if (items.length >= 6) {
                break;
              }
            }
          }

          if (cleanTerm.length >= 2) {
            if (askAiEnabled) {
              items.push({
                id: `discourse-ai:ask:${cleanTerm}`,
                label: i18n("discourse_ai.command_center.ask_ai", {
                  query: cleanTerm,
                }),
                icon: "discourse-sparkles",
                group: "search",
                modes: ["default"],
                keywords: ["ai", "ask", "search", "discover", cleanTerm],
                panel: {
                  component: AiCommandCenterDiscovery,
                  label: i18n("discourse_ai.discobot_discoveries.ask_ai"),
                  query: cleanTerm,
                  placeholder: i18n(
                    "discourse_ai.discobot_discoveries.search_placeholder"
                  ),
                },
              });
            } else {
              items.push({
                id: `discourse-ai:ask:${cleanTerm}`,
                label: i18n("discourse_ai.command_center.ask_ai", {
                  query: cleanTerm,
                }),
                icon: "discourse-sparkles",
                group: "search",
                modes: ["default"],
                keywords: ["ai", "ask", "bot", cleanTerm],
                perform: () => {
                  storeConversationDraft(sessionStore, cleanTerm);
                  appEvents.trigger("discourse-ai:restore-conversation-draft");
                  router.transitionTo("discourse-ai-bot-conversations", {
                    queryParams: { agent: null },
                  });
                },
              });
            }
          }

          return items;
        },
      });

      api.registerCommandCenterAction({
        id: "discourse-ai:summarize-topic",
        label: i18n("discourse_ai.command_center.summarize_topic"),
        icon: "discourse-sparkles",
        group: "contextual",
        keywords: ["ai", "summarize", "summary", "tldr"],
        condition: (context) =>
          Boolean(context.topic?.summarizable && !context.topic?.is_bot_pm),
        perform: (context) =>
          owner.lookup("service:floating-side-panel").show(AiSummaryModal, {
            model: {
              topic: context.topic,
              postStream: context.topic.postStream,
            },
          }),
      });

      api.registerCommandCenterAction({
        id: "discourse-ai:summarize-chat",
        label: i18n("discourse_ai.command_center.summarize_chat"),
        icon: "discourse-sparkles",
        group: "contextual",
        keywords: ["ai", "summarize", "summary", "chat", "channel"],
        condition: () => {
          const chat = owner.lookup("service:chat");
          const chatStateManager = owner.lookup("service:chat-state-manager");
          const isChatActive = Boolean(
            chatStateManager?.isFullPageActive ||
            (chatStateManager?.isDrawerActive &&
              chatStateManager?.isDrawerExpanded)
          );
          return Boolean(
            isChatActive &&
            chat?.activeChannel?.messageListMeta?.can_summarize_chat
          );
        },
        perform: () => {
          const chat = owner.lookup("service:chat");
          const chatChannelSummary = owner.lookup(
            "service:chat-channel-summary"
          );
          if (chat?.activeChannel?.id && chatChannelSummary) {
            chatChannelSummary.toggle(chat.activeChannel.id);
          }
        },
      });
    });
  },
};
