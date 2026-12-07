/* eslint-disable ember/no-side-effects */
import Component from "@glimmer/component";
import { cached, tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import didInsert from "@ember/render-modifiers/modifiers/did-insert";
import { LinkTo } from "@ember/routing";
import { later } from "@ember/runloop";
import { service } from "@ember/service";
import AdminUser from "discourse/admin/models/admin-user";
import BackButton from "discourse/components/back-button";
import Form from "discourse/components/form";
import { popupAjaxError } from "discourse/lib/ajax-error";
import {
  addUniqueValueToArray,
  removeValueFromArray,
} from "discourse/lib/array-tools";
import { AUTO_GROUPS } from "discourse/lib/constants";
import getURL from "discourse/lib/get-url";
import Group from "discourse/models/group";
import GroupChooser from "discourse/select-kit/components/group-chooser";
import DButton from "discourse/ui-kit/d-button";
import dBoundAvatarTemplate from "discourse/ui-kit/helpers/d-bound-avatar-template";
import dOnResize from "discourse/ui-kit/modifiers/d-on-resize";
import DSelectGroup from "discourse/ui-kit/select/recipes/groups/d-select-group";
import { selectOption } from "discourse/ui-kit/select/select-engine";
import { i18n } from "discourse-i18n";
import AiAgentCollapsableExample from "discourse/plugins/discourse-ai/discourse/components/ai-agent-example";
import AiLlmSelector from "discourse/plugins/discourse-ai/discourse/components/ai-llm-selector";
import AiToolSelector from "discourse/plugins/discourse-ai/discourse/components/ai-tool-selector";
import AiAgentMcpToolSelectorModal from "discourse/plugins/discourse-ai/discourse/components/modal/ai-agent-mcp-tool-selector-modal";
import AiAgentResponseFormatEditor from "discourse/plugins/discourse-ai/discourse/components/modal/ai-agent-response-format-editor";
import RagDocumentSources from "discourse/plugins/discourse-ai/discourse/components/rag-document-sources";
import RagOptionsFk from "discourse/plugins/discourse-ai/discourse/components/rag-options-fk";
import RagUploader from "discourse/plugins/discourse-ai/discourse/components/rag-uploader";
import AiAgentForcedTools from "./ai-agent-forced-tools.gjs";
import AiAgentToolCost from "./ai-agent-tool-cost.gjs";
import AiAgentToolSummary from "./ai-agent-tool-summary.gjs";
import AiAutomaticImageTools from "./ai-automatic-image-tools.gjs";
import AiAgentToolsModal from "./modal/ai-agent-tools-modal.gjs";

export default class AgentEditor extends Component {
  @service router;
  @service site;
  @service dialog;
  @service modal;
  @service toasts;
  @service siteSettings;

  @tracked allGroups = [];
  @tracked isSaving = false;
  @tracked formApi = null;

  formDataModel = null;
  formDataCache = null;

  @cached
  get formData() {
    const model = this.args.model;
    if (this.formDataModel === model) {
      return this.formDataCache;
    }

    const data = this.formDataFor(model);

    this.formDataModel = model;
    this.formDataCache = data;

    return data;
  }

  get cameFromBots() {
    return this.router.currentRoute?.queryParams?.source === "bots";
  }

  get chatPluginEnabled() {
    return this.siteSettings.chat_enabled;
  }

  get hasFloatingActions() {
    return this.args.model.isNew || this.formApi?.isDirty;
  }

  get hasAutomaticImageTools() {
    return Array.isArray(this.args.model.automatic_image_tools);
  }

  get allTools() {
    return this.args.agents.resultSetMeta.tools;
  }

  get allMcpServers() {
    return this.args.agents.resultSetMeta.mcp_servers || [];
  }

  get maxPixelValues() {
    const l = (key) =>
      i18n(`discourse_ai.ai_agent.vision_max_pixel_sizes.${key}`);
    return [
      { name: l("low"), id: 65536 },
      { name: l("medium"), id: 262144 },
      { name: l("high"), id: 1048576 },
    ];
  }

  get thinkingEffortValues() {
    return [
      "default",
      "none",
      "minimal",
      "low",
      "medium",
      "high",
      "xhigh",
      "max",
    ].map((id) =>
      selectOption(
        {
          id,
          name: i18n(`discourse_ai.ai_agent.thinking_effort_options.${id}`),
        },
        id === "default" ? { divider: "after" } : undefined
      )
    );
  }

  get forcedToolStrategies() {
    const content = [
      {
        id: -1,
        name: i18n("discourse_ai.ai_agent.tool_strategies.all"),
      },
    ];

    [1, 2, 5].forEach((i) => {
      content.push({
        id: i,
        name: i18n("discourse_ai.ai_agent.tool_strategies.replies", {
          count: i,
        }),
      });
    });

    return content;
  }

  get supportsAddressing() {
    return this.args.model.isNew || this.args.model.can_have_bot_user;
  }

  get adminUser() {
    // Work around user not being extensible.
    const userClone = Object.assign({}, this.args.model?.user);

    return AdminUser.create(userClone);
  }

  @cached
  get llmsById() {
    const map = {};
    for (const llm of this.args.agents.resultSetMeta.llms || []) {
      map[llm.id] = llm;
    }
    return map;
  }

  @action
  forcedToolStrategyName(count) {
    return this.forcedToolStrategies.find(({ id }) => id === Number(count))
      ?.name;
  }

  formDataFor(model) {
    const data = model.toPOJO();

    if (data.tools) {
      data.toolOptions = this.mapToolOptions(data.toolOptions, data.tools);
    }

    data.compression_threshold ??= 80;

    return data;
  }

  @action
  subagentCandidates(selectedIds = []) {
    const selected = new Set(selectedIds);

    return this.args.agents.content
      .filter((agent) => agent.id !== this.args.model.id)
      .filter((agent) => agent.enabled || selected.has(agent.id))
      .map((agent) => {
        const localizedName = agent.enabled
          ? agent.name
          : i18n("discourse_ai.ai_agent.subagent_disabled", {
              name: agent.name,
            });
        return {
          id: agent.id,
          name: localizedName,
          disabled: !agent.enabled,
        };
      });
  }

  @action
  subagentTool(selectedIds = []) {
    if (!selectedIds.length) {
      return null;
    }

    return {
      name: i18n("discourse_ai.ai_agent.subagent_tool_name"),
      tokenCount: this.args.model.subagent_tool_token_count || 0,
    };
  }

  @action
  async updateAllGroups() {
    const groups = await Group.findAll({ include_everyone: true });

    // Backwards-compatibility code. TODO(roman): Remove 01-09-2025
    const hasEveryoneGroup = groups.find(
      (g) => g.id === AUTO_GROUPS.everyone.id
    );
    if (!hasEveryoneGroup) {
      groups.push(this.site.groupsById[AUTO_GROUPS.everyone.id]);
    }

    this.allGroups = groups;
  }

  @action
  registerFormApi(api) {
    this.formApi = api;
  }

  @action
  async save(data) {
    const isNew = this.args.model.isNew;
    this.isSaving = true;

    try {
      const agentToSave = Object.assign(
        this.args.model,
        this.args.model.fromPOJO(data)
      );

      await agentToSave.save();
      await this.formApi.setProperties(this.formDataFor(agentToSave));
      this.formApi.commit();
      this.#sortAgents();

      if (isNew) {
        addUniqueValueToArray(this.args.agents.content, agentToSave);
        await this.router.replaceWith(
          "adminPlugins.show.discourse-ai-agents.edit",
          agentToSave,
          { queryParams: { source: this.cameFromBots ? "bots" : null } }
        );
      }
      this.toasts.success({
        data: { message: i18n("discourse_ai.ai_agent.saved") },
        duration: "short",
      });
    } catch (e) {
      popupAjaxError(e);
    } finally {
      later(() => {
        this.isSaving = false;
      }, 1000);
    }
  }

  @action
  delete() {
    return this.dialog.confirm({
      message: i18n("discourse_ai.ai_agent.confirm_delete"),
      didConfirm: () => {
        return this.args.model.destroyRecord().then(() => {
          removeValueFromArray(this.args.agents.content, this.args.model);
          this.router.transitionTo(
            "adminPlugins.show.discourse-ai-agents.index"
          );
        });
      },
    });
  }

  @action
  async toggleEnabled(form, value, { set }) {
    await set("enabled", value);
    await this.persistField(form, "enabled", value);
  }

  @action
  async togglePriority(form, value, { set }) {
    await set("priority", value);
    await this.persistField(form, "priority", value, true);
  }

  @action
  async createUser(form) {
    try {
      let user = await this.args.model.createUser();
      form.set("user", user);
      form.set("user_id", user.id);
    } catch (e) {
      popupAjaxError(e);
    }
  }

  @action
  updateUploads(form, newUploads) {
    form.set("rag_uploads", newUploads);
  }

  @action
  async removeUpload(form, currentUploads, upload) {
    const updatedUploads = currentUploads.filter(
      (file) => file.id !== upload.id
    );

    await form.set("rag_uploads", updatedUploads);

    if (!this.args.model.isNew) {
      await this.persistField(form, "rag_uploads", updatedUploads);
    }
  }

  @action
  updateToolNames(form, currentData, updatedTools) {
    const removedTools =
      currentData?.tools?.filter((ct) => !updatedTools.includes(ct)) || [];
    const updatedOptions = this.mapToolOptions(
      currentData.toolOptions,
      updatedTools
    );

    form.setProperties({
      tools: updatedTools,
      toolOptions: updatedOptions,
    });

    if (currentData.forcedTools?.length > 0) {
      const updatedForcedTools = currentData.forcedTools.filter(
        (fct) => !removedTools.includes(fct)
      );
      form.set("forcedTools", updatedForcedTools);
    }
  }

  @action
  availableForcedTools(tools = []) {
    return this.allTools.filter((tool) => tools.includes(tool.id));
  }

  // Provider-native tools are only offered when the agent forces a default LLM
  // whose provider supports the tool.
  supportedNativeToolIds(forceDefaultLlm, defaultLlmId) {
    if (!forceDefaultLlm || !defaultLlmId) {
      return [];
    }
    return this.llmsById[defaultLlmId]?.supported_native_tools || [];
  }

  @action
  availableTools(data) {
    const supported = this.supportedNativeToolIds(
      data?.force_default_llm,
      data?.default_llm_id
    );
    return this.allTools.filter((tool) => {
      if (!tool.native) {
        return true;
      }
      return supported.includes(tool.id.replace("native-", ""));
    });
  }

  pruneNativeTools(form, data, forceDefaultLlm, defaultLlmId) {
    const supported = this.supportedNativeToolIds(
      forceDefaultLlm,
      defaultLlmId
    );
    const tools = data.tools || [];
    const kept = tools.filter((toolId) => {
      if (!toolId.startsWith("native-")) {
        return true;
      }
      return supported.includes(toolId.replace("native-", ""));
    });
    if (kept.length !== tools.length) {
      this.updateToolNames(form, data, kept);
    }
  }

  @action
  onDefaultLlmChange(form, data, value) {
    form.set("default_llm_id", value);
    this.pruneNativeTools(form, data, data.force_default_llm, value);
  }

  @action
  onForceDefaultLlmChange(form, data, value, { set }) {
    set("force_default_llm", value);
    this.pruneNativeTools(form, data, value, data.default_llm_id);
  }

  mcpServerById(serverId) {
    return this.allMcpServers.find((item) => item.id === serverId);
  }

  selectedMcpToolNames(serverId, mcpServerToolNames = {}) {
    // Draft form state may use numeric keys, while persisted JSON keys are strings.
    return mcpServerToolNames[serverId] || mcpServerToolNames[`${serverId}`];
  }

  selectedMcpTools(serverId, mcpServerToolNames = {}) {
    const server = this.mcpServerById(serverId);
    const tools = server?.tools || [];
    const selectedToolNames = this.selectedMcpToolNames(
      serverId,
      mcpServerToolNames
    );

    if (!selectedToolNames?.length) {
      return tools;
    }

    const selectedToolSet = new Set(selectedToolNames);
    return tools.filter((tool) => selectedToolSet.has(tool.name));
  }

  @action
  selectedToolsWithTokens(tools) {
    return (tools || []).map((toolId) => {
      const tool = this.allTools.find((t) => t.id === toolId);
      return {
        id: toolId,
        name: tool?.name || toolId,
        native: tool?.native,
        deferable: tool?.deferable === true,
        tokenCount: tool?.token_count || 0,
      };
    });
  }

  @action
  toolDiscoveryCost(tools, forcedTools, system) {
    const discovery = this.args.agents.resultSetMeta.settings.tool_discovery;
    if (system || !discovery || tools.length < discovery.minimum_tools) {
      return null;
    }

    const forced = new Set(forcedTools);
    const eager = tools.filter(
      (tool) => !tool.deferable || forced.has(tool.id)
    );
    if (eager.length === tools.length) {
      return null;
    }

    return {
      upfrontToolIds: eager.map((tool) => tool.id),
      discoveryTokenCount: discovery.token_count,
    };
  }

  @action
  openTools(form, data) {
    const selection = data.tools || [];
    const available = this.availableTools(data);
    const availableIds = new Set(available.map((tool) => tool.id));
    const tools = [
      ...available,
      ...this.selectedToolsWithTokens(
        selection.filter((id) => !availableIds.has(id))
      ),
    ];

    this.modal.show(AiAgentToolsModal, {
      model: {
        tools,
        selection,
        selectionDisabled: data.system,
        llms: this.args.agents.resultSetMeta.llms,
        forceableTools: this.allTools,
        forcedToolStrategies: this.forcedToolStrategies,
        data: {
          forcedTools: data.forcedTools,
          forced_tool_count: data.forced_tool_count,
          tools: selection,
          toolOptions: this.mapToolOptions(
            data.toolOptions,
            tools.map((tool) => tool.id)
          ),
          require_approval: data.require_approval,
        },
        onApply: (selectedIds, draft) => {
          const toolOptions = { ...data.toolOptions };
          selectedIds.forEach((id) => {
            if (draft.toolOptions[id]) {
              toolOptions[id] = draft.toolOptions[id];
            }
          });

          this.updateToolNames(form, { ...data, toolOptions }, selectedIds);
          form.setProperties({
            forcedTools: (draft.forcedTools || []).filter((id) =>
              selectedIds.includes(id)
            ),
            forced_tool_count: draft.forced_tool_count,
            require_approval: draft.require_approval,
          });
        },
      },
    });
  }

  @action
  selectedMcpServers(serverIds, mcpServerToolNames = {}) {
    return (serverIds || []).map((serverId) => {
      const server = this.mcpServerById(serverId);
      const tools = server?.tools || [];
      const selectedTools = this.selectedMcpTools(serverId, mcpServerToolNames);

      return {
        id: serverId,
        name: server?.name || serverId,
        toolCount: server?.tool_count || 0,
        tokenCount: server?.token_count || 0,
        selectedToolCount: selectedTools.length,
        selectedTokenCount: selectedTools.reduce(
          (sum, tool) => sum + (tool.token_count || 0),
          0
        ),
        allToolsEnabled: !this.selectedMcpToolNames(
          serverId,
          mcpServerToolNames
        )?.length,
        tools,
        lastHealthStatus: server?.last_health_status,
      };
    });
  }

  @action
  showExamples(data) {
    return data.examples?.length > 0 || !data.system;
  }

  @action
  addExamplesPair(form, data) {
    const newExamples = [...data.examples, ["", ""]];
    form.set("examples", newExamples);
  }

  @action
  updateMcpServerIds(form, currentData, updatedServerIds) {
    const normalizedToolNames = {};

    Object.entries(currentData.mcp_server_tool_names || {}).forEach(
      ([serverId, toolNames]) => {
        const normalizedServerId = Number(serverId);
        if (updatedServerIds.includes(normalizedServerId)) {
          normalizedToolNames[normalizedServerId] = toolNames;
        }
      }
    );

    form.setProperties({
      mcp_server_ids: updatedServerIds,
      mcp_server_tool_names: normalizedToolNames,
    });
  }

  @action
  openMcpToolSelector(form, currentData, server) {
    this.modal.show(AiAgentMcpToolSelectorModal, {
      model: {
        serverName: server.name,
        tools: server.tools || [],
        selectedToolNames: this.selectedMcpToolNames(
          server.id,
          currentData.mcp_server_tool_names || {}
        ),
        onSave: (selectedToolNames) => {
          const updatedToolNames = {
            ...(currentData.mcp_server_tool_names || {}),
          };
          let updatedServerIds = [...(currentData.mcp_server_ids || [])];

          if (selectedToolNames?.length) {
            updatedToolNames[server.id] = selectedToolNames;
          } else {
            delete updatedToolNames[server.id];
          }

          if (selectedToolNames?.length === 0) {
            updatedServerIds = updatedServerIds.filter(
              (id) => id !== server.id
            );
          } else if (!updatedServerIds.includes(server.id)) {
            updatedServerIds = [...updatedServerIds, server.id];
          }

          form.setProperties({
            mcp_server_ids: updatedServerIds,
            mcp_server_tool_names: updatedToolNames,
          });
        },
      },
    });
  }

  mapToolOptions(currentOptions, toolNames) {
    const updatedOptions = Object.assign({}, currentOptions);

    toolNames.forEach((toolId) => {
      const tool = this.allTools.find((item) => item.id === toolId);
      const toolOptions = tool?.options;

      if (!toolOptions || updatedOptions[toolId]) {
        return;
      }

      const mappedOptions = {};
      Object.keys(toolOptions).forEach((key) => {
        mappedOptions[key] = null;
      });

      updatedOptions[toolId] = mappedOptions;
    });

    return updatedOptions;
  }

  async persistField(form, field, newValue, sortAgents) {
    if (!this.args.model.isNew) {
      try {
        const args = {};
        args[field] = newValue;

        await this.args.model.update(args);
        form.commitField(field);
        if (sortAgents) {
          this.#sortAgents();
        }
      } catch (e) {
        popupAjaxError(e);
      }
    }
  }

  @action
  exportAgent() {
    const exportUrl = `/admin/plugins/discourse-ai/ai-agents/${this.args.model.id}/export.json`;
    window.location.href = getURL(exportUrl);
  }

  @action
  duplicateAgent() {
    this.router.transitionTo("adminPlugins.show.discourse-ai-agents.new", {
      queryParams: { copyFrom: this.args.model.id },
    });
  }

  @action
  positionActions([entry]) {
    const editorElement = entry.target.closest(".ai-agent-editor");
    const formElement = editorElement?.querySelector(".form-kit");
    const actionsElement = formElement?.querySelector(".form-kit__actions");

    if (!formElement || !actionsElement) {
      return;
    }

    const { width } = formElement.getBoundingClientRect();
    const { height } = actionsElement.getBoundingClientRect();
    actionsElement.style.width = `${width}px`;
    formElement.style.setProperty("--ai-agent-actions-height", `${height}px`);
  }

  #sortAgents() {
    // .sort is done in place and agents.content is a tracked array.
    this.args.agents.content.sort((a, b) => {
      if (a.priority && !b.priority) {
        return -1;
      } else if (!a.priority && b.priority) {
        return 1;
      } else {
        return a.name.localeCompare(b.name);
      }
    });
  }

  <template>
    {{#if this.cameFromBots}}
      <BackButton
        @label="admin.users.bots.back"
        @model="bots"
        @route="adminUsersList.show"
      />
    {{else}}
      <BackButton
        @label="discourse_ai.ai_agent.back"
        @route="adminPlugins.show.discourse-ai-agents"
      />
    {{/if}}
    <div
      class="ai-agent-editor"
      {{didInsert this.updateAllGroups @model.id}}
      {{dOnResize this.positionActions}}
    >
      <Form
        class={{if this.hasFloatingActions "has-floating-actions"}}
        @commitOnSubmit={{false}}
        @data={{this.formData}}
        @onRegisterApi={{this.registerFormApi}}
        @onSubmit={{this.save}}
        as |form data|
      >
        <form.Field
          @disabled={{data.system}}
          @format="large"
          @name="name"
          @title={{i18n "discourse_ai.ai_agent.name"}}
          @type="input"
          @validation="required|length:1,100"
          as |field|
        >
          <field.Control />
        </form.Field>

        <form.Field
          @disabled={{data.system}}
          @format="large"
          @name="description"
          @title={{i18n "discourse_ai.ai_agent.description"}}
          @type="textarea"
          @validation="required|length:1,2000"
          as |field|
        >
          <field.Control />
        </form.Field>

        <form.Field
          @disabled={{data.system}}
          @format="full"
          @name="system_prompt"
          @title={{i18n "discourse_ai.ai_agent.system_prompt"}}
          @type="textarea"
          @validation="required|length:1,100000"
          as |field|
        >
          <field.Control @autoResize={{true}} />
        </form.Field>

        <AiAgentResponseFormatEditor @data={{data}} @form={{form}} />

        <form.Field
          @format="large"
          @name="default_llm_id"
          @title={{i18n "discourse_ai.ai_agent.default_llm"}}
          @tooltip={{i18n "discourse_ai.ai_agent.default_llm_help"}}
          @type="custom"
          as |field|
        >
          <field.Control>
            <AiLlmSelector
              class="ai-agent-editor__llms"
              @field={{field}}
              @llms={{@agents.resultSetMeta.llms}}
              @onChange={{fn this.onDefaultLlmChange form data}}
              @value={{field.value}}
            />
          </field.Control>
        </form.Field>

        {{#if (and (not @model.isNew) data.default_llm_id)}}
          <form.Field
            @format="large"
            @name="force_default_llm"
            @onSet={{fn this.onForceDefaultLlmChange form data}}
            @showTitle={{false}}
            @title={{i18n "discourse_ai.ai_agent.force_default_llm"}}
            @type="checkbox"
            as |field|
          >
            <field.Control />
          </form.Field>
        {{/if}}

        <form.Field
          @format="large"
          @name="allowed_group_ids"
          @title={{i18n "discourse_ai.ai_agent.allowed_groups"}}
          @type="custom"
          as |field|
        >
          <field.Control>
            {{! TODO (select-kit-replacement-cleanup) }}
            {{#if this.siteSettings.enable_new_select_controls}}
              <DSelectGroup
                @describedBy={{field.describedBy}}
                @disabled={{field.disabled}}
                @id={{field.id}}
                @invalid={{if field.error true false}}
                @multiple={{true}}
                @onChange={{field.set}}
                @options={{this.allGroups}}
                @texts={{hash ariaLabel=field.title}}
                @value={{data.allowed_group_ids}}
              />
            {{else}}
              {{! TODO (select-kit-replacement-cleanup) }}
              <GroupChooser
                @content={{this.allGroups}}
                @onChange={{field.set}}
                @value={{data.allowed_group_ids}}
              />
            {{/if}}
          </field.Control>
        </form.Field>

        <form.Field
          @format="large"
          @name="vision_enabled"
          @showTitle={{false}}
          @title={{i18n "discourse_ai.ai_agent.vision_enabled"}}
          @tooltip={{i18n "discourse_ai.ai_agent.vision_enabled_help"}}
          @type="checkbox"
          as |field|
        >
          <field.Control />
        </form.Field>

        {{#if data.vision_enabled}}
          <form.Field
            @format="large"
            @name="vision_max_pixels"
            @onSet={{this.onChangeMaxPixels}}
            @title={{i18n "discourse_ai.ai_agent.vision_max_pixels"}}
            @type="select"
            as |field|
          >
            <field.Control
              @includeNone={{false}}
              @options={{this.maxPixelValues}}
              @variant="static"
            />
          </form.Field>
        {{/if}}

        {{#if
          (and
            (not data.system) this.siteSettings.ai_llm_temperature_top_p_enabled
          )
        }}
          <form.Field
            @disabled={{data.system}}
            @format="large"
            @name="temperature"
            @title={{i18n "discourse_ai.ai_agent.temperature"}}
            @tooltip={{i18n "discourse_ai.ai_agent.temperature_help"}}
            @type="input-number"
            as |field|
          >
            <field.Control lang="en" step="any" />
          </form.Field>

          <form.Field
            @disabled={{data.system}}
            @format="large"
            @name="top_p"
            @title={{i18n "discourse_ai.ai_agent.top_p"}}
            @tooltip={{i18n "discourse_ai.ai_agent.top_p_help"}}
            @type="input-number"
            as |field|
          >
            <field.Control lang="en" step="any" />
          </form.Field>
        {{/if}}

        <form.Field
          @format="large"
          @name="thinking_effort"
          @title={{i18n "discourse_ai.ai_agent.thinking_effort"}}
          @tooltip={{i18n "discourse_ai.ai_agent.thinking_effort_help"}}
          @type="select"
          as |field|
        >
          <field.Control
            @options={{this.thinkingEffortValues}}
            @variant="static"
          />
        </form.Field>

        <form.Field
          @format="large"
          @name="max_turn_tokens"
          @title={{i18n "discourse_ai.ai_agent.max_turn_tokens"}}
          @tooltip={{i18n "discourse_ai.ai_agent.max_turn_tokens_help"}}
          @type="input-number"
          as |field|
        >
          <field.Control lang="en" @min={{1}} />
        </form.Field>

        <form.Field
          @format="large"
          @name="compression_threshold"
          @showOptional={{false}}
          @title={{i18n "discourse_ai.ai_agent.compression_threshold"}}
          @tooltip={{i18n "discourse_ai.ai_agent.compression_threshold_help"}}
          @type="input-number"
          as |field|
        >
          <field.Control lang="en" @max={{99}} @min={{20}} />
        </form.Field>

        <form.Field
          @format="large"
          @name="show_thinking"
          @showTitle={{false}}
          @title={{i18n "discourse_ai.ai_agent.show_thinking"}}
          @tooltip={{i18n "discourse_ai.ai_agent.show_thinking_help"}}
          @type="checkbox"
          as |field|
        >
          <field.Control />
        </form.Field>

        {{#if (this.showExamples data)}}
          <form.Section
            @subtitle={{i18n "discourse_ai.ai_agent.examples.examples_help"}}
            @title={{i18n "discourse_ai.ai_agent.examples.title"}}
          >
            {{#unless data.system}}
              <form.Container>
                <form.Button
                  class="btn-default ai-agent-editor__new_example"
                  @action={{fn this.addExamplesPair form data}}
                  @label="discourse_ai.ai_agent.examples.new"
                />
              </form.Container>
            {{/unless}}

            {{#if (gt data.examples.length 0)}}
              <form.Collection
                @name="examples"
                as |exCollection exCollectionIdx|
              >
                <AiAgentCollapsableExample
                  @exampleNumber={{exCollectionIdx}}
                  @examplesCollection={{exCollection}}
                  @form={{form}}
                  @system={{data.system}}
                />
              </form.Collection>
            {{/if}}
          </form.Section>
        {{/if}}

        {{#let
          (this.selectedMcpServers
            data.mcp_server_ids data.mcp_server_tool_names
          )
          (this.selectedToolsWithTokens data.tools)
          (this.subagentTool data.subagent_ids)
          as |selectedMcpServers selectedTools subagentTool|
        }}
          <form.Section @title={{i18n "discourse_ai.ai_agent.ai_tools"}}>
            {{#if this.hasAutomaticImageTools}}
              <AiAutomaticImageTools @tools={{@model.automatic_image_tools}} />
              <AiAgentToolCost
                @forcedTools={{data.forcedTools}}
                @mcpServers={{selectedMcpServers}}
                @subagentTool={{subagentTool}}
                @tools={{selectedTools}}
              />
              <AiAgentForcedTools
                @availableTools={{this.availableForcedTools data.tools}}
                @disabled={{data.system}}
                @forcedTools={{data.forcedTools}}
                @form={{form}}
                @strategies={{this.forcedToolStrategies}}
              />
            {{else}}
              <form.Field
                @format="full"
                @name="tools"
                @showTitle={{false}}
                @title={{i18n "discourse_ai.ai_agent.tools"}}
                @type="custom"
                as |field|
              >
                <field.Control>
                  <AiAgentToolSummary
                    @forcedStrategy={{this.forcedToolStrategyName
                      data.forced_tool_count
                    }}
                    @forcedTools={{this.selectedToolsWithTokens
                      data.forcedTools
                    }}
                    @onManage={{fn this.openTools form data}}
                    @requiresApproval={{data.require_approval}}
                    @tools={{selectedTools}}
                  >
                    <:contextCost>
                      <AiAgentToolCost
                        @forcedTools={{data.forcedTools}}
                        @mcpServers={{selectedMcpServers}}
                        @subagentTool={{subagentTool}}
                        @toolDiscovery={{this.toolDiscoveryCost
                          selectedTools
                          data.forcedTools
                          data.system
                        }}
                        @tools={{selectedTools}}
                      />
                    </:contextCost>
                  </AiAgentToolSummary>
                </field.Control>
              </form.Field>
            {{/if}}

            {{#if this.allMcpServers.length}}
              <form.Field
                @format="large"
                @name="mcp_server_ids"
                @title={{i18n "discourse_ai.ai_agent.mcp_servers"}}
                @type="custom"
                as |field|
              >
                <field.Control>
                  <AiToolSelector
                    @content={{this.allMcpServers}}
                    @disabled={{data.system}}
                    @field={{field}}
                    @onChange={{fn this.updateMcpServerIds form data}}
                    @value={{field.value}}
                  />
                </field.Control>
              </form.Field>

              <p class="ai-agent-editor__mcp-server-help">
                {{i18n "discourse_ai.ai_agent.mcp_server_tools_help"}}
              </p>
            {{/if}}

            {{#if data.mcp_server_ids.length}}
              <div class="ai-agent-editor__mcp-server-summary">
                {{#each selectedMcpServers as |server|}}
                  <div class="ai-agent-editor__mcp-server-item">
                    <div class="ai-agent-editor__mcp-server-item-main">
                      <span class="ai-agent-editor__mcp-server-name">
                        {{server.name}}
                      </span>
                      <div class="ai-agent-editor__mcp-server-meta">
                        <span>
                          {{#if server.allToolsEnabled}}
                            {{i18n
                              "discourse_ai.ai_agent.mcp_server_enabled_tool_count"
                              count=server.selectedToolCount
                            }}
                          {{else}}
                            {{i18n
                              "discourse_ai.ai_agent.mcp_server_enabled_tools"
                              count=server.selectedToolCount
                              total=server.toolCount
                            }}
                          {{/if}}
                        </span>
                        <span>
                          {{i18n
                            "discourse_ai.ai_agent.mcp_server_tokens_only"
                            tokens=server.selectedTokenCount
                          }}
                        </span>
                        <span
                          class="ai-agent-editor__mcp-server-health
                            {{if
                              (eq server.lastHealthStatus 'healthy')
                              '--healthy'
                              '--unhealthy'
                            }}"
                        >
                          {{if
                            (eq server.lastHealthStatus "healthy")
                            (i18n "discourse_ai.mcp_servers.healthy")
                            (i18n "discourse_ai.mcp_servers.unhealthy")
                          }}
                        </span>
                      </div>
                    </div>
                    <DButton
                      class="btn-default btn-small ai-agent-editor__mcp-server-action"
                      @action={{fn this.openMcpToolSelector form data server}}
                      @label={{if
                        server.allToolsEnabled
                        "discourse_ai.ai_agent.mcp_server_choose_tools"
                        "discourse_ai.ai_agent.mcp_server_edit_tools"
                      }}
                    />
                  </div>
                {{/each}}
              </div>
            {{/if}}

            {{#if this.hasAutomaticImageTools}}
              <form.Field
                @format="large"
                @name="require_approval"
                @title={{i18n "discourse_ai.ai_agent.require_approval"}}
                @tooltip={{i18n "discourse_ai.ai_agent.require_approval_help"}}
                @type="checkbox"
                as |field|
              >
                <field.Control />
              </form.Field>
            {{/if}}
          </form.Section>
        {{/let}}

        <form.Section @title={{i18n "discourse_ai.ai_agent.subagents"}}>
          <form.Field
            @format="large"
            @name="subagent_ids"
            @title={{i18n "discourse_ai.ai_agent.subagent_selection"}}
            @tooltip={{i18n "discourse_ai.ai_agent.subagents_help"}}
            @type="custom"
            as |field|
          >
            <field.Control>
              <AiToolSelector
                @content={{this.subagentCandidates field.value}}
                @disabled={{data.system}}
                @field={{field}}
                @onChange={{field.set}}
                @value={{field.value}}
              />
            </field.Control>
          </form.Field>

          {{#if data.subagent_ids.length}}
            <p class="ai-agent-editor__subagent-summary">
              {{i18n
                "discourse_ai.ai_agent.subagents_summary"
                count=data.subagent_ids.length
              }}
            </p>
          {{/if}}
        </form.Section>

        {{#if this.siteSettings.ai_embeddings_enabled}}
          <form.Section @title={{i18n "discourse_ai.rag.title"}}>
            <form.Container
              @format="full"
              @subtitle={{i18n "discourse_ai.rag.sources.description"}}
              @title={{i18n "discourse_ai.rag.sources.title"}}
            >
              <RagDocumentSources
                @disabled={{data.system}}
                @form={{form}}
                @isNew={{@model.isNew}}
                @sources={{data.rag_document_sources}}
              />
            </form.Container>

            <form.Field
              @format="full"
              @name="rag_uploads"
              @title={{i18n "discourse_ai.rag.uploads.title"}}
              @type="custom"
              as |field|
            >
              <field.Control>
                <RagUploader
                  @allowImages={{@agents.resultSetMeta.settings.rag_images_enabled}}
                  @onRemove={{fn this.removeUpload form field.value}}
                  @target={{data}}
                  @targetName="AiAgent"
                  @updateUploads={{fn this.updateUploads form}}
                />
              </field.Control>
            </form.Field>

            <RagOptionsFk
              @allowImages={{@agents.resultSetMeta.settings.rag_images_enabled}}
              @data={{data}}
              @form={{form}}
              @llms={{@agents.resultSetMeta.llms}}
            >
              <form.Field
                @format="large"
                @name="rag_conversation_chunks"
                @title={{i18n "discourse_ai.ai_agent.rag_conversation_chunks"}}
                @tooltip={{i18n
                  "discourse_ai.ai_agent.rag_conversation_chunks_help"
                }}
                @type="input-number"
                as |field|
              >
                <field.Control lang="en" step="any" />
              </form.Field>
            </RagOptionsFk>
          </form.Section>
        {{/if}}

        <form.Section @title={{i18n "discourse_ai.ai_agent.ai_bot.title"}}>
          <form.Field
            @name="enabled"
            @onSet={{fn this.toggleEnabled form}}
            @title={{i18n "discourse_ai.ai_agent.enabled"}}
            @type="toggle"
            as |field|
          >
            <field.Control />
          </form.Field>

          <form.Field
            @name="priority"
            @onSet={{fn this.togglePriority form}}
            @title={{i18n "discourse_ai.ai_agent.priority"}}
            @tooltip={{i18n "discourse_ai.ai_agent.priority_help"}}
            @type="toggle"
            as |field|
          >
            <field.Control />
          </form.Field>

          {{#if this.supportsAddressing}}
            {{#unless @model.isNew}}
              <form.Container
                class="ai-agent-editor__ai_bot_user"
                @title={{i18n "discourse_ai.ai_agent.user"}}
                @tooltip={{unless
                  data.user
                  (i18n "discourse_ai.ai_agent.create_user_help")
                }}
              >
                {{#if data.user}}
                  <a
                    class="avatar"
                    data-user-card={{data.user.username}}
                    href={{data.user.path}}
                  >
                    {{dBoundAvatarTemplate data.user.avatar_template "small"}}
                  </a>
                  <LinkTo @model={{this.adminUser}} @route="adminUser">
                    {{data.user.username}}
                  </LinkTo>
                {{else}}
                  <form.Button
                    class="btn-default ai-agent-editor__create-user"
                    @action={{fn this.createUser form}}
                    @label="discourse_ai.ai_agent.create_user"
                  />
                {{/if}}
              </form.Container>
            {{/unless}}

            <form.Field
              @format="large"
              @name="allow_personal_messages"
              @showTitle={{false}}
              @title={{i18n "discourse_ai.ai_agent.allow_personal_messages"}}
              @tooltip={{i18n
                "discourse_ai.ai_agent.allow_personal_messages_help"
              }}
              @type="checkbox"
              as |field|
            >
              <field.Control />
            </form.Field>

            <form.Field
              @format="large"
              @name="allow_topic_mentions"
              @showTitle={{false}}
              @title={{i18n "discourse_ai.ai_agent.allow_topic_mentions"}}
              @tooltip={{i18n
                "discourse_ai.ai_agent.allow_topic_mentions_help"
              }}
              @type="checkbox"
              as |field|
            >
              <field.Control />
            </form.Field>

            {{#if this.chatPluginEnabled}}
              <form.Field
                @format="large"
                @name="allow_chat_direct_messages"
                @showTitle={{false}}
                @title={{i18n
                  "discourse_ai.ai_agent.allow_chat_direct_messages"
                }}
                @tooltip={{i18n
                  "discourse_ai.ai_agent.allow_chat_direct_messages_help"
                }}
                @type="checkbox"
                as |field|
              >
                <field.Control />
              </form.Field>

              <form.Field
                @format="large"
                @name="allow_chat_channel_mentions"
                @showTitle={{false}}
                @title={{i18n
                  "discourse_ai.ai_agent.allow_chat_channel_mentions"
                }}
                @tooltip={{i18n
                  "discourse_ai.ai_agent.allow_chat_channel_mentions_help"
                }}
                @type="checkbox"
                as |field|
              >
                <field.Control />
              </form.Field>
            {{/if}}
          {{/if}}
        </form.Section>

        <form.Actions
          class={{if this.hasFloatingActions "is-floating"}}
          {{dOnResize this.positionActions}}
        >
          <form.Submit />

          {{#unless @model.isNew}}
            <form.Button
              class="btn-default ai-agent-editor__duplicate"
              @action={{this.duplicateAgent}}
              @icon="copy"
              @label="discourse_ai.ai_agent.duplicate"
            />
          {{/unless}}

          {{#unless (or @model.isNew @model.system)}}
            <form.Button
              class="btn-default ai-agent-editor__export"
              @action={{this.exportAgent}}
              @label="discourse_ai.ai_agent.export"
            />
            <form.Button
              class="btn-danger"
              @action={{this.delete}}
              @icon="trash-can"
              @label="discourse_ai.ai_agent.delete"
            />
          {{/unless}}
        </form.Actions>
      </Form>
    </div>
  </template>
}
