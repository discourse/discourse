import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { concat } from "@ember/helper";
import { action } from "@ember/object";
import { LinkTo } from "@ember/routing";
import { service } from "@ember/service";
import AdminConfigAreaEmptyList from "discourse/admin/components/admin-config-area-empty-list";
import DMenu from "discourse/float-kit/components/d-menu";
import { ajax } from "discourse/lib/ajax";
import { popupAjaxError } from "discourse/lib/ajax-error";
import { removeValueFromArray } from "discourse/lib/array-tools";
import DBreadcrumbsItem from "discourse/ui-kit/d-breadcrumbs-item";
import DButton from "discourse/ui-kit/d-button";
import DComboButton from "discourse/ui-kit/d-combo-button";
import DDropdownMenu from "discourse/ui-kit/d-dropdown-menu";
import DFilterControls from "discourse/ui-kit/d-filter-controls";
import DFilterInput from "discourse/ui-kit/d-filter-input";
import DPageSubheader from "discourse/ui-kit/d-page-subheader";
import DPill from "discourse/ui-kit/d-pill";
import dAvatar from "discourse/ui-kit/helpers/d-avatar";
import dConcatClass from "discourse/ui-kit/helpers/d-concat-class";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import DSelect from "discourse/ui-kit/select/d-select";
import { selectOption } from "discourse/ui-kit/select/select-engine";
import { i18n } from "discourse-i18n";
import AiAgent from "discourse/plugins/discourse-ai/discourse/admin/models/ai-agent";
import AiAgentEditor from "./ai-agent-editor.gjs";

const ExternalAgentStatus = <template>
  {{#if (not @enabled)}}
    <DPill
      @label={{i18n "discourse_ai.ai_agent.external.list_status.disabled"}}
    />
  {{else if
    (or
      (not @setup.feature_enabled)
      (not @setup.bot_available)
      (not @setup.api_keys.global)
    )
  }}
    <DPill
      @label={{i18n "discourse_ai.ai_agent.external.list_status.needs_setup"}}
      @type="danger"
    />
  {{else if (not @setup.api_keys.last_used_at)}}
    <DPill
      @label={{i18n "discourse_ai.ai_agent.external.list_status.key_unused"}}
      @type="warning"
    />
  {{else}}
    <DPill
      @label={{i18n "discourse_ai.ai_agent.external.list_status.active"}}
      @type="success"
    />
  {{/if}}
</template>;

const LAYOUT_BUTTONS = [
  {
    id: "table",
    label: "discourse_ai.layout.table",
    icon: "discourse-table",
  },
  {
    id: "card",
    label: "discourse_ai.layout.card",
    icon: "table",
  },
];

export default class AiAgentListEditor extends Component {
  @service adminPluginNavManager;
  @service keyValueStore;
  @service capabilities;
  @service dialog;
  @service router;
  @service site;
  @service siteSettings;

  @tracked currentLayout = LAYOUT_BUTTONS[0];
  @tracked duplicateFilter = "";

  constructor() {
    super(...arguments);
    const savedLayoutId = this.keyValueStore.get("ai-agent-list-layout");
    if (savedLayoutId) {
      const found = LAYOUT_BUTTONS.find((b) => b.id === savedLayoutId);
      if (found) {
        this.currentLayout = found;
      }
    }
  }

  get searchableProps() {
    return ["name", "description"];
  }

  get hasAgents() {
    return (this.args.agents?.content?.length || 0) > 0;
  }

  get filteredDuplicateAgents() {
    const filter = this.duplicateFilter.trim().toLocaleLowerCase();
    const agents = (this.args.agents?.content || [])
      .filter((agent) => !agent.external_bot)
      .sort((a, b) => a.name.localeCompare(b.name));

    if (!filter) {
      return agents;
    }

    return agents.filter((agent) =>
      agent.name.toLocaleLowerCase().includes(filter)
    );
  }

  /** The layouts as options, with their names translated. */
  get layoutOptions() {
    return LAYOUT_BUTTONS.map((button) =>
      selectOption(button, { label: i18n(button.label) })
    );
  }

  get newAgentButtonClasses() {
    return this.site.mobileView
      ? "btn-transparent"
      : "btn-primary btn-small d-page-action-button";
  }

  get dropdownOptions() {
    let features = [];
    (this.args.agents?.content || []).forEach((agent) => {
      (agent.features || []).forEach((feature) => {
        if (feature?.module_name && !features.includes(feature.module_name)) {
          features.push(feature.module_name);
        }
      });
    });
    features.sort();
    return [
      {
        value: "all",
        label: i18n("discourse_ai.ai_agent.filters.all_features"),
        filterFn: () => true,
      },
      ...features.map((name) => ({
        value: name,
        label: i18n(`discourse_ai.features.${name}.name`),
        filterFn: (agent) =>
          (agent.features || []).some(
            (feature) => feature.module_name === name
          ),
      })),
    ];
  }

  @action
  async toggleEnabled(agent) {
    const oldValue = agent.enabled;
    const newValue = !oldValue;

    try {
      agent.set("enabled", newValue);
      await agent.save();
    } catch (err) {
      agent.set("enabled", oldValue);
      popupAjaxError(err);
    }
  }

  @action
  onRegisterApi(api) {
    this.dMenu = api;
  }

  @action
  changeLayout(layoutId) {
    const found = LAYOUT_BUTTONS.find((b) => b.id === layoutId);
    if (found) {
      this.currentLayout = found;
      this.keyValueStore.set({
        key: "ai-agent-list-layout",
        value: layoutId,
      });
    }
  }

  @action
  onLayoutSelect(layoutId) {
    this.changeLayout(layoutId);
    this.dMenu.close();
  }

  @action
  newAgent() {
    this.router.transitionTo("adminPlugins.show.discourse-ai-agents.new", {
      queryParams: { copyFrom: null },
    });
  }

  @action
  registerDuplicateMenu(api) {
    this.duplicateMenu = api;
  }

  @action
  filterDuplicateAgents(event) {
    this.duplicateFilter = event.target.value;
  }

  @action
  clearDuplicateFilter() {
    this.duplicateFilter = "";
  }

  @action
  async duplicateAgent(agent) {
    await this.duplicateMenu.close();
    this.router.transitionTo("adminPlugins.show.discourse-ai-agents.new", {
      queryParams: { copyFrom: agent.id },
    });
  }

  @action
  importAgent() {
    const fileInput = document.createElement("input");
    fileInput.type = "file";
    fileInput.accept = ".json";
    fileInput.style.display = "none";
    fileInput.onchange = (event) => this.handleFileSelect(event);
    document.body.appendChild(fileInput);
    fileInput.click();
    document.body.removeChild(fileInput);
  }

  @action
  handleFileSelect(event) {
    const file = event.target.files[0];
    if (!file) {
      return;
    }

    const reader = new FileReader();
    reader.onload = (e) => {
      try {
        const json = JSON.parse(e.target.result);
        this.uploadAgent(json);
      } catch {
        this.dialog.alert(i18n("discourse_ai.ai_agent.import_error_not_json"));
      }
    };
    reader.readAsText(file);
  }

  uploadAgent(agentData, force = false) {
    let url = `/admin/plugins/discourse-ai/ai-agents/import.json`;
    const payload = agentData;
    if (force) {
      payload.force = true;
    }

    return ajax(url, {
      type: "POST",
      data: JSON.stringify(payload),
      contentType: "application/json",
    })
      .then((result) => {
        const agentPayload = result.ai_agent || result;
        let agent = AiAgent.create(agentPayload);
        let existingAgent = this.args.agents.content.find(
          (item) => item.id === agent.id
        );
        if (existingAgent) {
          removeValueFromArray(this.args.agents.content, existingAgent);
        }
        this.args.agents.content.unshift(agent);
      })
      .catch((error) => {
        if (error.jqXHR?.status === 422) {
          const missingSubagents =
            error.jqXHR.responseJSON?.conflicts?.subagents;
          if (missingSubagents?.length) {
            this.dialog.alert(
              i18n("discourse_ai.ai_agent.import_error_missing_subagents", {
                names: missingSubagents.join(", "),
              })
            );
            return;
          }

          this.dialog.confirm({
            message:
              i18n("discourse_ai.ai_agent.import_error_conflict", {
                name: agentData.agent?.name ?? agentData.persona?.name,
              }) +
              "\n" +
              error.jqXHR.responseJSON?.errors?.join("\n"),
            confirmButtonLabel: "discourse_ai.ai_agent.overwrite",
            didConfirm: () => this.uploadAgent(agentData, true),
          });
        } else {
          popupAjaxError(error);
        }
      });
  }

  <template>
    <DBreadcrumbsItem
      @label={{i18n "discourse_ai.ai_agent.short_title"}}
      @path="/admin/plugins/{{this.adminPluginNavManager.currentPlugin.name}}/ai-agents"
    />
    <section class="ai-agent-list-editor__current admin-detail">
      {{#if @currentAgent}}
        <AiAgentEditor @agents={{@agents}} @model={{@currentAgent}} />
      {{else}}
        <DPageSubheader
          @descriptionLabel={{i18n "discourse_ai.ai_agent.agent_description"}}
          @learnMoreUrl="https://meta.discourse.org/t/ai-bot-agents/306099"
          @titleLabel={{i18n "discourse_ai.ai_agent.short_title"}}
        >
          <:actions as |actions|>
            <actions.Default
              class="ai-agent-list-editor__connect-bot-button"
              @icon="plug"
              @label="discourse_ai.ai_agent.external.connect"
              @route="adminPlugins.show.discourse-ai-agents.external-new"
            />
            {{#if this.hasAgents}}
              <actions.Wrapped>
                <DComboButton
                  aria-label={{i18n "discourse_ai.ai_agent.new_group"}}
                  class="ai-agent-list-editor__new-combo"
                  @btnTypeClass={{this.newAgentButtonClasses}}
                  @hasMenu={{true}}
                  as |combo|
                >
                  <combo.Button
                    class="ai-agent-list-editor__new-button"
                    @action={{this.newAgent}}
                    @ariaLabel="discourse_ai.ai_agent.new"
                    @icon="plus"
                    @label="discourse_ai.ai_agent.new"
                  />
                  <combo.Menu
                    aria-label={{i18n "discourse_ai.ai_agent.duplicate"}}
                    @autofocus={{true}}
                    @identifier="duplicate-agent-menu"
                    @modalForMobile={{true}}
                    @onClose={{this.clearDuplicateFilter}}
                    @onRegisterApi={{this.registerDuplicateMenu}}
                    @title={{i18n "discourse_ai.ai_agent.duplicate"}}
                    @triggerClass="ai-agent-list-editor__duplicate-menu"
                  >
                    <div class="ai-agent-list-editor__duplicate-picker">
                      <DFilterInput
                        aria-label={{i18n
                          "discourse_ai.ai_agent.duplicate_search"
                        }}
                        autofocus
                        data-test-duplicate-agent-filter
                        placeholder={{i18n
                          "discourse_ai.ai_agent.duplicate_search"
                        }}
                        @filterAction={{this.filterDuplicateAgents}}
                        @icons={{hash left="magnifying-glass"}}
                        @onClearInput={{this.clearDuplicateFilter}}
                        @value={{this.duplicateFilter}}
                      />
                      <DDropdownMenu
                        class="ai-agent-list-editor__duplicate-results"
                        as |dropdown|
                      >
                        {{#each this.filteredDuplicateAgents as |agent|}}
                          <dropdown.item>
                            <DButton
                              class="btn-transparent"
                              data-test-duplicate-agent-option
                              @action={{fn this.duplicateAgent agent}}
                              @icon="copy"
                              @translatedLabel={{agent.name}}
                            />
                          </dropdown.item>
                        {{else}}
                          <li
                            class="ai-agent-list-editor__duplicate-empty"
                            role="status"
                          >
                            {{i18n "discourse_ai.ai_agent.filters.no_results"}}
                          </li>
                        {{/each}}
                      </DDropdownMenu>
                    </div>
                  </combo.Menu>
                </DComboButton>
              </actions.Wrapped>
            {{/if}}
          </:actions>
          <:moreActions as |actions|>
            <actions.Default
              class="ai-agent-list-editor__import-button"
              @action={{this.importAgent}}
              @icon="upload"
              @label="discourse_ai.ai_agent.import"
            />
          </:moreActions>
        </DPageSubheader>
        {{#if @agents.content}}
          <DFilterControls
            @array={{@agents.content}}
            @dropdownOptions={{this.dropdownOptions}}
            @dropdownVariant="typeahead"
            @inputPlaceholder={{i18n "discourse_ai.ai_agent.filters.text"}}
            @noResultsMessage={{i18n
              "discourse_ai.ai_agent.filters.no_results"
            }}
            @searchableProps={{this.searchableProps}}
          >
            <:actions>
              {{! TODO (select-kit-replacement-cleanup): Remove the legacy branch after rollout. }}
              {{#if
                (and
                  this.capabilities.viewport.md
                  this.siteSettings.enable_new_select_controls
                )
              }}
                <DSelect
                  class="ai-agent-list-editor__layout"
                  @clearMode="never"
                  @icon={{this.currentLayout.icon}}
                  @iconField="icon"
                  @iconOnly={{true}}
                  @onChange={{this.changeLayout}}
                  @options={{this.layoutOptions}}
                  @placement="bottom-end"
                  @showCaret={{false}}
                  @texts={{hash ariaLabel=(i18n "discourse_ai.layout.label")}}
                  @value={{this.currentLayout.id}}
                  @variant="static"
                />
              {{else if this.capabilities.viewport.md}}
                <DMenu
                  @autofocus={{true}}
                  @identifier="agent-list-layout"
                  @modalForMobile={{true}}
                  @onRegisterApi={{this.onRegisterApi}}
                  @triggerClass="btn-default btn-icon"
                >
                  <:trigger>
                    {{dIcon this.currentLayout.icon}}
                  </:trigger>
                  <:content>
                    <DDropdownMenu as |dropdown|>
                      {{#each LAYOUT_BUTTONS as |button|}}
                        <dropdown.item>
                          <DButton
                            class="btn-transparent"
                            @action={{fn this.onLayoutSelect button.id}}
                            @icon={{button.icon}}
                            @label={{button.label}}
                          />
                        </dropdown.item>
                      {{/each}}
                    </DDropdownMenu>
                  </:content>
                </DMenu>
              {{/if}}
            </:actions>
            <:content as |filteredAgents|>
              <table
                class={{dConcatClass
                  "content-list ai-agent-list-editor d-table"
                  (concat "--layout-" this.currentLayout.id)
                }}
              >
                <thead class="d-table__header">
                  <tr>
                    <th>{{i18n "discourse_ai.ai_agent.name"}}</th>
                    <th>{{i18n "discourse_ai.llms.short_title"}}</th>
                    <th>{{i18n "discourse_ai.features.short_title"}}</th>
                  </tr>
                </thead>
                <tbody>
                  {{#each filteredAgents as |agent|}}
                    <tr
                      class={{dConcatClass
                        "ai-agent-list__row d-table__row"
                        (if agent.priority "--priority")
                        (if agent.enabled "--enabled")
                      }}
                      data-agent-id={{agent.id}}
                    >
                      <td class="d-table__cell --overview">
                        <div class="ai-agent-list__name-with-description">
                          <h3 class="ai-agent-list__name">
                            {{#if agent.user}}
                              {{dAvatar agent.user imageSize="tiny"}}
                            {{/if}}
                            {{agent.name}}
                          </h3>
                          <div class="ai-agent-list__description">
                            {{agent.description}}
                          </div>
                        </div>
                      </td>
                      <td class="ai-agent-list__llms">
                        {{#if agent.external_bot}}
                          <span class="--card-label">
                            {{i18n "discourse_ai.ai_agent.external.replies"}}
                          </span>
                          <div class="ai-agent-list__external-bot">
                            <span>{{dIcon "plug"}}
                              {{i18n
                                "discourse_ai.ai_agent.external.label"
                              }}</span>
                            <ExternalAgentStatus
                              @enabled={{agent.enabled}}
                              @setup={{agent.setup}}
                            />
                          </div>
                        {{else if agent.default_llm}}
                          <span class="--card-label">
                            {{i18n "discourse_ai.ai_agent.llms_list"}}
                          </span>
                          <DButton
                            class="btn-flat btn-small ai-agent-list__row-item-feature"
                            @route="adminPlugins.show.discourse-ai-llms.edit"
                            @routeModels={{agent.default_llm.id}}
                            @translatedLabel={{agent.default_llm.display_name}}
                          />
                        {{/if}}
                      </td>
                      <td class="ai-agent-list__features">
                        {{#if agent.features.length}}
                          <span class="--card-label">
                            {{i18n
                              "discourse_ai.ai_agent.features_list"
                              count=agent.features.length
                            }}
                          </span>
                          {{#each agent.features as |feature index|}}
                            <span class="ai-agent-list__feature-list">
                              {{#if (gt index 0)}}, {{/if}}
                              <DButton
                                class="btn-flat btn-small ai-agent-list__row-item-feature"
                                @route="adminPlugins.show.discourse-ai-features.edit"
                                @routeModels={{feature.module_name}}
                                @translatedLabel={{i18n
                                  (concat
                                    "discourse_ai.features."
                                    feature.module_name
                                    ".name"
                                  )
                                }}
                              />
                            </span>
                          {{/each}}
                        {{/if}}
                      </td>
                      <td class="d-table__cell --controls">
                        <LinkTo
                          class="btn btn-default btn-text btn-small"
                          @model={{if agent.external_bot agent.id agent}}
                          @route={{if
                            agent.external_bot
                            "adminPlugins.show.discourse-ai-agents.external-edit"
                            "adminPlugins.show.discourse-ai-agents.edit"
                          }}
                        >{{i18n "discourse_ai.ai_agent.edit"}} </LinkTo>
                      </td>
                    </tr>
                  {{/each}}
                </tbody>
              </table>
            </:content>
          </DFilterControls>
        {{else}}
          <AdminConfigAreaEmptyList
            @ctaAction={{this.newAgent}}
            @ctaClass="ai-agent-list-editor__empty-new-button"
            @ctaLabel="discourse_ai.ai_agent.new"
            @emptyLabel="discourse_ai.ai_agent.no_agents"
          />
        {{/if}}
      {{/if}}
    </section>
  </template>
}
