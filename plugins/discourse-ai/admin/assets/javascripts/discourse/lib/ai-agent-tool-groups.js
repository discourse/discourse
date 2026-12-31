import { i18n } from "discourse-i18n";

const TOOL_GROUPS = {
  content: [
    "CreateArtifact",
    "ReadArtifact",
    "UpdateArtifact",
    "CreateTopic",
    "CreatePost",
    "UpdateTopic",
    "SetPostDeleted",
    "MarkAsSolved",
    "SetPostReaction",
    "SetTopicVote",
    "Read",
    "ReadTopicPosts",
    "ReadPost",
    "GetPostReplies",
    "GetTopicViewStats",
    "ListLatestPosts",
    "ListTopics",
    "FilterTopics",
    "SearchPosts",
    "ListEvents",
    "ListChatChannels",
    "GetChatMessages",
    "SendChatMessage",
    "ReadDocumentationIndex",
    "ListUnindexedDocumentationTopics",
    "EditDocumentationIndex",
    "Search",
    "SearchUploadedDocuments",
    "Researcher",
    "Summarize",
    "SetTopicSummary",
    "DraftReference",
  ],
  categories_tags: [
    "ListCategories",
    "FindCategory",
    "GetCategory",
    "CreateCategory",
    "EditCategory",
    "DeleteCategory",
    "SetCategoryPermissions",
    "ChangeTopicCategory",
    "ListTags",
    "CreateTag",
    "EditTag",
    "ChangeTopicTags",
    "SearchTagGroups",
    "ListTagGroups",
    "GetTagGroup",
    "CreateTagGroup",
    "UpdateTagGroup",
    "DeleteTagGroup",
  ],
  moderation: [
    "AddReviewableNote",
    "CloseTopic",
    "SetTopicPin",
    "DeleteTopic",
    "EditPost",
    "FlagPost",
    "ListReviewables",
    "GetReviewQueueCount",
    "GetReviewable",
    "ListReviewableTopics",
    "GetPostRevision",
    "GetUserModerationSummary",
    "LockPost",
    "MovePosts",
    "PerformReviewableAction",
    "SetSlowMode",
    "SetTopicTimer",
    "SilenceUser",
    "SuspendUser",
    "UnlistTopic",
    "UnsilenceUser",
    "UnsuspendUser",
  ],
  site_settings: [
    "ChangeSiteSetting",
    "ListUpcomingChanges",
    "ReadSiteSetting",
    "ListSiteSettings",
    "SearchDiscourseNavigation",
    "SearchSettings",
    "SettingContext",
    "ListMcpActivity",
    "ConnectAiApp",
    "ListWebhooks",
    "GetWebhook",
    "ListWebhookDeliveries",
    "CreateWebhook",
    "UpdateWebhook",
    "DeleteWebhook",
    "PingWebhook",
    "RedeliverWebhookEvent",
    "GetSetupGuide",
    "ListReports",
    "GetReport",
    "GetSourceVersion",
    "ReadSource",
    "SearchSource",
    "ListAuthoringGuides",
    "ReadAuthoringGuide",
  ],
  appearance: [
    "ActivateAppearanceChange",
    "EnableMcpThemeAccess",
    "GenerateAppearanceChange",
    "InstallPopularTheme",
    "ListThemes",
    "GetTheme",
    "CreateTheme",
    "UpdateTheme",
    "DeleteTheme",
    "SetThemeCode",
    "InstallTheme",
    "SyncRemoteTheme",
    "UploadThemeAsset",
    "UpdateThemeSetting",
    "UpdateThemeTranslations",
    "ListAppearanceChanges",
    "RevertAppearanceChange",
    "SaveAppearanceChange",
    "ThemeAppHandoff",
  ],
  users: [
    "Assign",
    "GrantBadge",
    "ListUsers",
    "ListUserAccounts",
    "CreateUserAccount",
    "ManageUserActivation",
    "GetCurrentUser",
    "UpdateUser",
    "SetUserStatus",
    "ListBookmarks",
    "ListNotifications",
    "GetDraft",
    "SaveDraft",
    "DeleteDraft",
    "UploadFile",
    "ListPrivateMessages",
    "ReadPrivateMessage",
    "CreatePrivateMessage",
    "ReplyPrivateMessage",
    "InviteToPrivateMessage",
    "GetUser",
    "GetUserSummary",
    "ListUserPosts",
    "ListUserActions",
    "ListDirectoryItems",
    "ListGroups",
    "GetGroup",
    "ListGroupMembers",
    "ListGroupMembershipRequests",
    "CreateGroup",
    "UpdateGroup",
    "DeleteGroup",
    "ManageGroupMembers",
    "InviteGroupMembers",
    "ManageGroupOwners",
    "ManageGroupMembership",
    "HandleGroupMembershipRequest",
    "ListGroupPosts",
  ],
  data: [
    "DbSchema",
    "DataTableQuery",
    "DataTableSchema",
    "DataTableWrite",
    "GetQuery",
    "RunQuery",
    "CreateQuery",
    "UpdateQuery",
    "DeleteQuery",
  ],
  workflows: ["CreateWorkflow", "GenerateWorkflow"],
};

const groupByToolId = new Map(
  Object.entries(TOOL_GROUPS).flatMap(([group, ids]) =>
    ids.map((id) => [id, group])
  )
);

function groupId(tool) {
  if (tool.native) {
    return "model";
  }
  if (tool.id.startsWith("custom-")) {
    return "custom";
  }
  if (tool.id.startsWith("Workflow")) {
    return "workflows";
  }
  return groupByToolId.get(tool.id) ?? "uncategorized";
}

export function groupAgentTools(tools) {
  const groups = new Map();
  const connectors = new Map();
  for (const tool of tools) {
    if (tool.mcpServer) {
      const { id: serverId, name } = tool.mcpServer;
      if (!connectors.has(serverId)) {
        connectors.set(serverId, {
          id: `mcp-${serverId}`,
          name,
          mcpServer: tool.mcpServer,
          assignmentOnly: tool.assignmentOnly,
          tools: [],
        });
      }
      connectors.get(serverId).tools.push(tool);
      continue;
    }

    const id = groupId(tool);
    if (!groups.has(id)) {
      groups.set(id, []);
    }
    groups.get(id).push(tool);
  }

  const localGroups = [
    ...Object.keys(TOOL_GROUPS),
    "model",
    "custom",
    "uncategorized",
  ]
    .filter((id) => groups.has(id))
    .map((id) => ({
      id,
      name: i18n(`discourse_ai.ai_agent.tool_groups.${id}`),
      tools: groups.get(id),
    }));
  return [...localGroups, ...connectors.values()];
}
