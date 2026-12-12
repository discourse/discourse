import Component from "@glimmer/component";
import { cached, tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import didInsert from "@ember/render-modifiers/modifiers/did-insert";
import { schedule } from "@ember/runloop";
import { service } from "@ember/service";
import { modifier } from "ember-modifier";
import Form from "discourse/components/form";
import DTooltip from "discourse/float-kit/components/d-tooltip";
import { deepEqual } from "discourse/lib/object";
import DButton from "discourse/ui-kit/d-button";
import DModal from "discourse/ui-kit/d-modal";
import DModalCancel from "discourse/ui-kit/d-modal-cancel";
import DNativeSelect from "discourse/ui-kit/d-native-select";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import dUniqueId from "discourse/ui-kit/helpers/d-unique-id";
import DSelect from "discourse/ui-kit/select/d-select";
import { i18n } from "discourse-i18n";
import AiAgentToolOptions from "discourse/plugins/discourse-ai/discourse/components/ai-agent-tool-options";
import { groupAgentTools } from "../../lib/ai-agent-tool-groups.js";

function normalize(value) {
  return (value ?? "").trim().toLocaleLowerCase();
}

function matchesTool(tool, query) {
  return [tool.name, tool.help, tool.mcpName, tool.mcpServer?.name].some(
    (value) => normalize(value).includes(query)
  );
}

function nameRank(tool, query) {
  const name = normalize(tool.name);
  if (name === query) {
    return 0;
  }
  return name.startsWith(query) ? 1 : 2;
}

const setIndeterminate = modifier((element, [indeterminate]) => {
  element.indeterminate = indeterminate;
});

const ToolDescription = <template>
  {{#if @tool.help}}
    {{#if (and @tool.mcpServer (gt @tool.help.length 200))}}
      <details class="ai-agent-tools-modal__description">
        <summary
          aria-label={{i18n
            "discourse_ai.ai_agent.tools_modal.tool_description"
            name=@tool.name
          }}
        >
          <span class="ai-agent-tools-modal__description-preview">
            {{@tool.help}}
          </span>
          <span class="ai-agent-tools-modal__description-label">
            {{i18n "discourse_ai.ai_agent.tools_modal.description"}}
          </span>
        </summary>
        <p>{{@tool.help}}</p>
      </details>
    {{else}}
      <p>{{@tool.help}}</p>
    {{/if}}
  {{/if}}
</template>;

const ConfigureToolButton = <template>
  <DButton
    class="btn-default btn-small"
    data-tool-options={{@tool.id}}
    @action={{@onConfigure}}
    @actionParam={{@tool}}
    @forwardEvent={{true}}
    @label="discourse_ai.ai_agent.tools_modal.configure"
    @translatedAriaLabel={{i18n
      "discourse_ai.ai_agent.tools_modal.configure_tool"
      name=@tool.name
    }}
  />
</template>;

/**
 * Limits the listed tools to one group, or to none. Given `@sections`, the groups are
 * listed under their section's label.
 */
class ToolGroupPicker extends Component {
  @service siteSettings;

  get groups() {
    return this.args.sections
      ? this.args.sections.flatMap((section) => section.groups)
      : this.args.groups;
  }

  @action
  sectionLabel(id) {
    return this.args.sections.find((section) => section.id === id)?.label;
  }

  @action
  sectionOf(group) {
    return this.args.sections.find((section) => section.groups.includes(group))
      ?.id;
  }

  <template>
    {{! TODO (select-kit-replacement-cleanup): Remove the legacy branch after rollout. }}
    {{#if this.siteSettings.enable_new_select_controls}}
      <DSelect
        ...attributes
        @groupBy={{if @sections this.sectionOf}}
        @groupHeader={{if @sections this.sectionLabel}}
        @noneOption={{true}}
        @onChange={{@onChange}}
        @options={{this.groups}}
        @texts={{hash
          ariaLabel=(i18n "discourse_ai.ai_agent.tools_modal.groups")
          noneLabel=(i18n "discourse_ai.ai_agent.tools_modal.all_groups")
        }}
        @value={{@value}}
        @variant="static"
      />
    {{else}}
      <DNativeSelect
        aria-label={{i18n "discourse_ai.ai_agent.tools_modal.groups"}}
        ...attributes
        @nonePlaceholder={{i18n "discourse_ai.ai_agent.tools_modal.all_groups"}}
        @onChange={{@onChange}}
        @value={{@value}}
        as |select|
      >
        {{#if @sections}}
          {{#each @sections key="id" as |section|}}
            {{#if section.label}}
              <optgroup label={{section.label}}>
                {{#each section.groups key="id" as |group|}}
                  <select.Option
                    @value={{group.id}}
                  >{{group.name}}</select.Option>
                {{/each}}
              </optgroup>
            {{else}}
              {{#each section.groups key="id" as |group|}}
                <select.Option
                  @value={{group.id}}
                >{{group.name}}</select.Option>
              {{/each}}
            {{/if}}
          {{/each}}
        {{else}}
          {{#each @groups key="id" as |group|}}
            <select.Option @value={{group.id}}>{{group.name}}</select.Option>
          {{/each}}
        {{/if}}
      </DNativeSelect>
    {{/if}}
  </template>
}

export default class AiAgentToolsModal extends Component {
  @tracked catalogQuery = "";
  @tracked selectedQuery = "";
  @tracked view = "catalog";
  @tracked activeGroup = null;
  @tracked configuringTool = null;
  @tracked draftSelection;
  @tracked formApi;

  formId = dUniqueId();

  #configureButton;
  #formElement;
  #listScroll = 0;
  #catalogScroll = 0;

  get selection() {
    return this.draftSelection ?? this.args.model.selection;
  }

  get selectedOnly() {
    return this.view === "selected";
  }

  get browsingCatalog() {
    return !this.selectedOnly && !this.configuringTool;
  }

  get query() {
    return this.selectedOnly ? this.selectedQuery : this.catalogQuery;
  }

  get requiresApproval() {
    return (
      this.formApi?.get("require_approval") ??
      this.args.model.data.require_approval ??
      false
    );
  }

  @cached
  get selectedIds() {
    return new Set(this.selection);
  }

  @cached
  get forcedIds() {
    return new Set(
      this.formApi?.get("forcedTools") ?? this.args.model.data.forcedTools
    );
  }

  @cached
  get forceableIds() {
    return new Set(this.args.model.forceableTools.map((tool) => tool.id));
  }

  @cached
  get assignmentOnlyIds() {
    return new Set(
      this.args.model.tools
        .filter((tool) => tool.assignmentOnly)
        .map((tool) => tool.id)
    );
  }

  get selectionCount() {
    return this.selection.filter((id) => !this.assignmentOnlyIds.has(id))
      .length;
  }

  get catalogToolCount() {
    return this.args.model.tools.length - this.assignmentOnlyIds.size;
  }

  @cached
  get toolsForView() {
    return this.selectedOnly
      ? this.args.model.tools.filter((tool) => this.selectedIds.has(tool.id))
      : this.args.model.tools;
  }

  @cached
  get groups() {
    return groupAgentTools(this.toolsForView);
  }

  @cached
  get catalogSections() {
    const mcpGroups = this.groups.filter((group) => group.mcpServer);
    const localGroups = this.groups.filter((group) => !group.mcpServer);

    return [
      {
        id: "mcp",
        label: i18n("discourse_ai.ai_agent.mcp_servers"),
        groups: mcpGroups,
      },
      {
        id: "local",
        label: mcpGroups.length
          ? i18n("discourse_ai.ai_agent.tools_modal.groups")
          : null,
        groups: localGroups,
      },
    ].filter((section) => section.groups.length);
  }

  get activeToolGroup() {
    return this.groups.find(({ id }) => id === this.activeGroup);
  }

  @cached
  get visibleTools() {
    const tools = this.activeToolGroup?.tools ?? this.toolsForView;
    const query = normalize(this.query);

    return query
      ? tools
          .filter((tool) => matchesTool(tool, query))
          .sort(
            (first, second) => nameRank(first, query) - nameRank(second, query)
          )
      : tools;
  }

  get selectedRows() {
    const visibleIds = new Set(this.visibleTools.map((tool) => tool.id));
    const rows = this.groups.flatMap((group) =>
      group.tools
        .filter((tool) => visibleIds.has(tool.id))
        .map((tool) => ({ id: tool.id, group: group.name, tool }))
    );
    const query = normalize(this.query);
    return query
      ? rows.sort(
          (first, second) =>
            nameRank(first.tool, query) - nameRank(second.tool, query)
        )
      : rows;
  }

  get searchLabel() {
    return this.activeToolGroup
      ? i18n("discourse_ai.ai_agent.tools_modal.search_group", {
          name: this.activeToolGroup.name,
        })
      : i18n("discourse_ai.ai_agent.tools_modal.search");
  }

  get checkedVisibleCount() {
    return this.countSelected(this.visibleTools);
  }

  get allVisibleChecked() {
    return this.checkedVisibleCount === this.visibleTools.length;
  }

  get someVisibleChecked() {
    return this.checkedVisibleCount > 0 && !this.allVisibleChecked;
  }

  get showGroupPicker() {
    return this.groups.length > 1 || this.activeGroup;
  }

  get draftChanges() {
    const { selection, data } = this.args.model;
    const previous = new Set(selection);
    const added = this.selection.filter(
      (id) => !previous.has(id) && !this.assignmentOnlyIds.has(id)
    ).length;
    const removed = selection.filter(
      (id) => !this.selectedIds.has(id) && !this.assignmentOnlyIds.has(id)
    ).length;
    const assignmentChanged = [...this.assignmentOnlyIds].some(
      (id) => previous.has(id) !== this.selectedIds.has(id)
    );
    const options = this.formApi?.get("toolOptions") ?? data.toolOptions;
    const configured = this.selection.filter(
      (id) => !deepEqual(options[id], data.toolOptions[id])
    ).length;
    const previousForced = new Set(data.forcedTools);
    const strategy =
      this.formApi?.get("forced_tool_count") ?? data.forced_tool_count;
    const forcedChanged =
      this.forcedIds.size !== previousForced.size ||
      [...this.forcedIds].some((id) => !previousForced.has(id)) ||
      (this.forcedIds.size > 0 &&
        Number(strategy) !== Number(data.forced_tool_count));

    return [
      added &&
        i18n("discourse_ai.ai_agent.tools_modal.added", { count: added }),
      removed &&
        i18n("discourse_ai.ai_agent.tools_modal.removed", { count: removed }),
      assignmentChanged &&
        i18n("discourse_ai.ai_agent.tools_modal.mcp_assignment_changed"),
      configured &&
        i18n("discourse_ai.ai_agent.tools_modal.configured_count", {
          count: configured,
        }),
      forcedChanged && i18n("discourse_ai.ai_agent.tools_modal.forced_changed"),
      this.requiresApproval !== (data.require_approval ?? false) &&
        i18n("discourse_ai.ai_agent.tools_modal.approval_changed"),
    ]
      .filter(Boolean)
      .join(" · ");
  }

  get #scrollContainer() {
    return this.#formElement?.closest(".d-modal__body");
  }

  get #catalogResults() {
    return this.#formElement?.querySelector(
      ".ai-agent-tools-modal__catalog .ai-agent-tools-modal__results"
    );
  }

  @action
  isSelected(id) {
    return this.selectedIds.has(id);
  }

  @action
  isForced(id) {
    return this.forcedIds.has(id);
  }

  @action
  isConfigured(tool) {
    const values = this.formApi?.get("toolOptions")?.[tool.id];
    return Object.entries(tool.options ?? {}).some(([name, option]) => {
      const value = values?.[name];
      return (
        value != null &&
        value !== "" &&
        !deepEqual(
          value,
          option.default ?? (option.type === "boolean" ? false : null)
        )
      );
    });
  }

  @action
  countSelected(tools) {
    return tools.filter((tool) => this.selectedIds.has(tool.id)).length;
  }

  @action
  filterTools(event) {
    if (this.selectedOnly) {
      this.selectedQuery = event.target.value;
    } else {
      this.catalogQuery = event.target.value;
    }
    this.chooseGroup(this.activeGroup);
  }

  @action
  showView(view) {
    this.view = view;
    this.chooseGroup(null);
  }

  @action
  browseCatalog() {
    this.catalogQuery = "";
    this.showView("catalog");
    schedule("afterRender", () => this.#focusSearch());
  }

  @action
  chooseGroup(group) {
    this.activeGroup = group;
    if (this.#scrollContainer) {
      this.#scrollContainer.scrollTop = 0;
    }
    if (this.#catalogResults) {
      this.#catalogResults.scrollTop = 0;
    }
  }

  @action
  toggleTool(id, event) {
    this.#toggleTools([id], event.target.checked);
  }

  @action
  toggleVisibleTools(event) {
    this.#toggleTools(
      this.visibleTools.map((tool) => tool.id),
      event.target.checked
    );
  }

  @action
  canForce(id) {
    return this.forceableIds.has(id) || this.forcedIds.has(id);
  }

  @action
  toggleForcedTool(id, event) {
    const forcedIds = new Set(this.forcedIds);
    if (event.target.checked) {
      forcedIds.add(id);
    } else {
      forcedIds.delete(id);
    }
    this.formApi.set("forcedTools", [...forcedIds]);
  }

  @action
  configureTool(tool, event) {
    this.#configureButton = event.target.closest("button");
    this.#listScroll = this.#scrollContainer?.scrollTop ?? 0;
    this.#catalogScroll = this.#catalogResults?.scrollTop ?? 0;
    this.configuringTool = tool;
  }

  @action
  returnToTools() {
    this.configuringTool = null;
    schedule("afterRender", () => {
      this.#configureButton?.focus({ preventScroll: true });
      if (this.#scrollContainer) {
        this.#scrollContainer.scrollTop = this.#listScroll;
      }
      if (this.#catalogResults) {
        this.#catalogResults.scrollTop = this.#catalogScroll;
      }
    });
  }

  @action
  focusControl(element) {
    element.focus();
  }

  @action
  registerForm(element) {
    this.#formElement = element;
  }

  @action
  registerFormApi(api) {
    this.formApi = api;
  }

  @action
  toggleApproval(event) {
    this.formApi.set("require_approval", event.target.checked);
  }

  @action
  apply(data) {
    this.args.model.onApply(this.selection, data);
    this.args.closeModal();
  }

  #toggleTools(ids, checked) {
    const selection = new Set(this.selection);
    for (const id of ids) {
      if (checked) {
        selection.add(id);
      } else {
        selection.delete(id);
      }
    }
    this.draftSelection = [...selection];

    if (!checked && ids.some((id) => this.forcedIds.has(id))) {
      this.formApi.set(
        "forcedTools",
        [...this.forcedIds].filter((id) => selection.has(id))
      );
    }
  }

  #focusSearch() {
    this.#formElement
      .closest(".ai-agent-tools-modal")
      ?.querySelector(".ai-agent-tools-modal__search input")
      ?.focus();
  }

  <template>
    <DModal
      class="ai-agent-tools-modal --max has-search"
      @bodyClass="ai-agent-tools-modal__body"
      @closeModal={{@closeModal}}
      @submitOnEnter={{false}}
      @title={{i18n "discourse_ai.ai_agent.tool_summary.manage"}}
    >
      <:belowHeader>
        {{#unless this.configuringTool}}
          <div class="ai-agent-tools-modal__toolbar">
            <div class="ai-agent-tools-modal__views">
              <DButton
                aria-pressed={{if (eq this.view "catalog") "true" "false"}}
                class="btn-transparent ai-agent-tools-modal__view"
                @action={{fn this.showView "catalog"}}
                @label="discourse_ai.ai_agent.tools_modal.catalog"
              />
              <DButton
                aria-pressed={{if this.selectedOnly "true" "false"}}
                class="btn-transparent ai-agent-tools-modal__view"
                data-tools-view="selected"
                @action={{fn this.showView "selected"}}
                @translatedLabel={{i18n
                  "discourse_ai.ai_agent.tools_modal.selected"
                  count=this.selectionCount
                }}
              />
            </div>
            <div class="ai-agent-tools-modal__filters">
              <label class="ai-agent-tools-modal__search">
                <span class="sr-only">{{this.searchLabel}}</span>
                <input
                  placeholder={{this.searchLabel}}
                  type="search"
                  value={{this.query}}
                  {{on "input" this.filterTools}}
                />
              </label>
              {{#if (and this.selectedOnly this.showGroupPicker)}}
                <ToolGroupPicker
                  class="ai-agent-tools-modal__review-groups"
                  @groups={{this.groups}}
                  @onChange={{this.chooseGroup}}
                  @value={{this.activeGroup}}
                />
              {{else if (not this.selectedOnly)}}
                <DTooltip
                  @content={{i18n "discourse_ai.ai_agent.native_tools_help"}}
                  @icon="circle-question"
                />
              {{/if}}
            </div>
          </div>
        {{/unless}}
      </:belowHeader>

      <:body>
        <Form
          class={{if this.browsingCatalog "ai-agent-tools-modal__catalog-form"}}
          id={{this.formId}}
          @data={{@model.data}}
          @onRegisterApi={{this.registerFormApi}}
          @onSubmit={{this.apply}}
          {{didInsert this.registerForm}}
          as |form|
        >
          <div
            class="ai-agent-tools-modal__panel"
            hidden={{if this.configuringTool true}}
          >
            {{#if (and this.selectedOnly this.forcedIds.size)}}
              <form.Field
                @format="large"
                @name="forced_tool_count"
                @title={{i18n "discourse_ai.ai_agent.tools_modal.require_on"}}
                @type="select"
                as |field|
              >
                <field.Control
                  @includeNone={{false}}
                  @options={{@model.forcedToolStrategies}}
                  @variant="static"
                />
              </form.Field>
            {{/if}}

            <div
              class={{if
                this.selectedOnly
                "ai-agent-tools-modal__review"
                "ai-agent-tools-modal__catalog"
              }}
            >
              {{#unless this.selectedOnly}}
                <nav
                  aria-label={{i18n "discourse_ai.ai_agent.tools_modal.groups"}}
                  class="ai-agent-tools-modal__groups"
                >
                  <DButton
                    aria-current={{if this.activeGroup "false" "true"}}
                    class="btn-transparent ai-agent-tools-modal__group-button"
                    @action={{fn this.chooseGroup null}}
                  >
                    <span>{{i18n
                        "discourse_ai.ai_agent.tools_modal.all_groups"
                      }}</span>
                    <span
                      class="ai-agent-tools-modal__count"
                    >{{this.catalogToolCount}}</span>
                  </DButton>
                  {{#each this.catalogSections key="id" as |section|}}
                    <div class="ai-agent-tools-modal__group-section">
                      {{#if section.label}}
                        <div class="ai-agent-tools-modal__group-heading">
                          <span>
                            {{#if (eq section.id "mcp")}}
                              {{dIcon "plug"}}
                            {{/if}}
                            {{section.label}}
                          </span>
                          {{#if (eq section.id "mcp")}}
                            <span
                              class="ai-agent-tools-modal__group-count-label"
                            >
                              {{i18n
                                "discourse_ai.ai_agent.tools_modal.selected_count_label"
                              }}
                            </span>
                          {{/if}}
                        </div>
                      {{/if}}
                      {{#each section.groups key="id" as |group|}}
                        <DButton
                          aria-current={{if
                            (eq group.id this.activeGroup)
                            "true"
                            "false"
                          }}
                          class="btn-transparent ai-agent-tools-modal__group-button"
                          data-tool-group={{group.id}}
                          @action={{fn this.chooseGroup group.id}}
                          @translatedAriaLabel={{unless
                            group.assignmentOnly
                            (if
                              group.mcpServer
                              (i18n
                                "discourse_ai.ai_agent.tools_modal.mcp_group_count"
                                name=group.name
                                count=(this.countSelected group.tools)
                                total=group.tools.length
                              )
                              (i18n
                                "discourse_ai.ai_agent.tools_modal.group_count"
                                name=group.name
                                count=group.tools.length
                              )
                            )
                          }}
                        >
                          <span>{{group.name}}</span>
                          <span class="ai-agent-tools-modal__count">
                            {{#if group.assignmentOnly}}
                              {{i18n
                                (if
                                  (this.countSelected group.tools)
                                  "discourse_ai.ai_agent.tools_modal.mcp_server_assigned"
                                  "discourse_ai.ai_agent.tools_modal.mcp_server_unassigned"
                                )
                              }}
                            {{else if group.mcpServer}}
                              {{i18n
                                "discourse_ai.ai_agent.tools_modal.mcp_group_ratio"
                                count=(this.countSelected group.tools)
                                total=group.tools.length
                              }}
                            {{else}}
                              {{group.tools.length}}
                            {{/if}}
                          </span>
                        </DButton>
                      {{/each}}
                    </div>
                  {{/each}}
                </nav>
                <ToolGroupPicker
                  class="ai-agent-tools-modal__mobile-groups"
                  @onChange={{this.chooseGroup}}
                  @sections={{this.catalogSections}}
                  @value={{this.activeGroup}}
                />
              {{/unless}}

              <div class="ai-agent-tools-modal__results">
                {{#if this.visibleTools.length}}
                  {{#if this.selectedOnly}}
                    <table class="d-table ai-agent-tools-modal__selected-table">
                      <thead class="d-table__header">
                        <tr>
                          <th class="d-table__header-cell" scope="col">
                            {{i18n "discourse_ai.ai_agent.tools_modal.group"}}
                          </th>
                          <th class="d-table__header-cell" scope="col">
                            {{i18n "discourse_ai.ai_agent.tools_modal.tool"}}
                          </th>
                          <th
                            class="d-table__header-cell ai-agent-tools-modal__selected-action"
                            scope="col"
                          >
                            <span class="sr-only">{{i18n
                                "discourse_ai.ai_agent.tools_modal.configure"
                              }}</span>
                          </th>
                          <th
                            class="d-table__header-cell ai-agent-tools-modal__selected-action"
                            scope="col"
                          >
                            {{i18n
                              "discourse_ai.ai_agent.tools_modal.forced_status"
                            }}
                          </th>
                        </tr>
                      </thead>
                      <tbody class="d-table__body">
                        {{#each this.selectedRows key="id" as |row|}}
                          <tr class="d-table__row">
                            <td
                              class="d-table__cell --detail ai-agent-tools-modal__selected-group"
                            >
                              <span
                                aria-hidden="true"
                                class="d-table__mobile-label"
                              >
                                {{i18n
                                  "discourse_ai.ai_agent.tools_modal.group"
                                }}
                              </span>
                              {{row.group}}
                            </td>
                            <th
                              class="d-table__cell --overview ai-agent-tools-modal__selected-tool"
                              scope="row"
                            >
                              <span
                                class="d-table__overview-name"
                              >{{row.tool.name}}</span>
                              <ToolDescription @tool={{row.tool}} />
                              {{#if (this.isConfigured row.tool)}}
                                <div class="ai-agent-tools-modal__tool-status">
                                  <span>{{i18n
                                      "discourse_ai.ai_agent.tools_modal.configured_status"
                                    }}</span>
                                </div>
                              {{/if}}
                            </th>
                            <td
                              class="d-table__cell ai-agent-tools-modal__selected-action
                                {{unless row.tool.options '--empty'}}"
                            >
                              {{#if row.tool.options}}
                                <ConfigureToolButton
                                  @onConfigure={{this.configureTool}}
                                  @tool={{row.tool}}
                                />
                              {{/if}}
                            </td>
                            {{#let (this.canForce row.tool.id) as |forceable|}}
                              <td
                                class="d-table__cell --detail ai-agent-tools-modal__selected-action
                                  {{unless forceable '--empty'}}"
                              >
                                {{#if forceable}}
                                  <span
                                    aria-hidden="true"
                                    class="d-table__mobile-label"
                                  >
                                    {{i18n
                                      "discourse_ai.ai_agent.tools_modal.forced_status"
                                    }}
                                  </span>
                                  <input
                                    aria-label={{i18n
                                      "discourse_ai.ai_agent.tools_modal.force_tool"
                                      name=row.tool.name
                                    }}
                                    checked={{this.isForced row.tool.id}}
                                    data-force-tool={{row.tool.id}}
                                    disabled={{@model.selectionDisabled}}
                                    type="checkbox"
                                    {{on
                                      "change"
                                      (fn this.toggleForcedTool row.tool.id)
                                    }}
                                  />
                                {{/if}}
                              </td>
                            {{/let}}
                          </tr>
                        {{/each}}
                      </tbody>
                    </table>
                  {{else}}
                    <section>
                      <div class="ai-agent-tools-modal__results-header">
                        <div>
                          <h3 class="ai-agent-tools-modal__results-heading">
                            {{or
                              this.activeToolGroup.name
                              (i18n
                                "discourse_ai.ai_agent.tools_modal.all_groups"
                              )
                            }}
                          </h3>
                          {{#if
                            (or
                              this.activeToolGroup.mcpServer.last_health_status
                              (eq
                                this.activeToolGroup.mcpServer.available_for_agent
                                false
                              )
                            )
                          }}
                            <span class="ai-agent-tools-modal__tool-source">
                              {{i18n
                                (if
                                  (and
                                    (not
                                      (eq
                                        this.activeToolGroup.mcpServer.available_for_agent
                                        false
                                      )
                                    )
                                    (eq
                                      this.activeToolGroup.mcpServer.last_health_status
                                      "healthy"
                                    )
                                  )
                                  "discourse_ai.mcp_servers.healthy"
                                  "discourse_ai.mcp_servers.unhealthy"
                                )
                              }}
                            </span>
                          {{/if}}
                        </div>
                        {{#if
                          (and
                            this.activeToolGroup
                            (not this.activeToolGroup.assignmentOnly)
                          )
                        }}
                          <label
                            class="ai-agent-tools-modal__checkbox ai-agent-tools-modal__group-checkbox"
                          >
                            <input
                              checked={{this.allVisibleChecked}}
                              disabled={{@model.selectionDisabled}}
                              type="checkbox"
                              {{setIndeterminate this.someVisibleChecked}}
                              {{on "change" this.toggleVisibleTools}}
                            />
                            {{i18n
                              (if
                                this.query
                                "discourse_ai.ai_agent.tools_modal.check_all_matching"
                                "discourse_ai.ai_agent.tools_modal.check_all"
                              )
                              count=this.visibleTools.length
                            }}
                          </label>
                        {{/if}}
                      </div>
                      {{#each this.visibleTools key="id" as |tool|}}
                        <div class="ai-agent-tools-modal__tool">
                          <div class="ai-agent-tools-modal__tool-info">
                            <label class="ai-agent-tools-modal__tool-name">
                              <input
                                checked={{this.isSelected tool.id}}
                                data-tool-id={{tool.id}}
                                disabled={{@model.selectionDisabled}}
                                type="checkbox"
                                {{on "change" (fn this.toggleTool tool.id)}}
                              />
                              {{tool.name}}
                            </label>
                            <ToolDescription @tool={{tool}} />
                          </div>
                          {{#if
                            (and tool.mcpServer (not this.activeToolGroup))
                          }}
                            <span class="ai-agent-tools-modal__tool-source">
                              {{tool.mcpServer.name}}
                            </span>
                          {{/if}}
                          {{#if (and tool.options (this.isSelected tool.id))}}
                            <ConfigureToolButton
                              @onConfigure={{this.configureTool}}
                              @tool={{tool}}
                            />
                          {{/if}}
                        </div>
                      {{/each}}
                    </section>
                  {{/if}}
                {{else if (and this.selectedOnly (not this.selection.length))}}
                  <p class="ai-agent-tools-modal__empty">{{i18n
                      "discourse_ai.ai_agent.tool_summary.empty"
                    }}</p>
                  <DButton
                    class="btn-default"
                    @action={{this.browseCatalog}}
                    @label="discourse_ai.ai_agent.tools_modal.browse"
                  />
                {{else}}
                  <p class="ai-agent-tools-modal__empty">{{i18n
                      "discourse_ai.ai_agent.tools_modal.empty"
                    }}</p>
                {{/if}}
              </div>
            </div>
          </div>

          {{#if this.configuringTool}}
            <DButton
              class="btn-transparent"
              @action={{this.returnToTools}}
              @icon="arrow-left"
              @label="discourse_ai.ai_agent.tools_modal.back"
              {{didInsert this.focusControl}}
            />
            <AiAgentToolOptions
              @form={{form}}
              @llms={{@model.llms}}
              @tool={{this.configuringTool}}
            />
          {{/if}}
        </Form>
      </:body>

      <:aboveFooter>
        {{#unless this.configuringTool}}
          <div class="ai-agent-tools-modal__policy">
            <label class="ai-agent-tools-modal__checkbox">
              <input
                checked={{this.requiresApproval}}
                type="checkbox"
                {{on "change" this.toggleApproval}}
              />
              {{i18n "discourse_ai.ai_agent.require_approval"}}
            </label>
            <DTooltip
              @content={{i18n "discourse_ai.ai_agent.require_approval_help"}}
              @icon="circle-question"
            />
          </div>
        {{/unless}}
      </:aboveFooter>

      <:footer>
        <span aria-live="polite" class="ai-agent-tools-modal__selection-count">
          {{#if this.draftChanges}}
            {{this.draftChanges}}
          {{else if this.selectionCount}}
            {{i18n
              "discourse_ai.ai_agent.tool_summary.count"
              count=this.selectionCount
            }}
          {{else}}
            {{i18n "discourse_ai.ai_agent.tool_summary.empty"}}
          {{/if}}
        </span>
        <DModalCancel @close={{@closeModal}} />
        <DButton
          class="btn-primary ai-agent-tools-modal__apply"
          type="submit"
          @disabled={{not this.draftChanges}}
          @form={{this.formId}}
          @label="discourse_ai.ai_agent.tools_modal.apply"
        />
      </:footer>
    </DModal>
  </template>
}
