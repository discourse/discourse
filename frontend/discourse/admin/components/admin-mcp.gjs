import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { concat } from "@ember/helper";
import { action } from "@ember/object";
import { LinkTo } from "@ember/routing";
import { service } from "@ember/service";
import AdminConfigAreaCard from "discourse/admin/components/admin-config-area-card";
import AdminConfigAreaEmptyList from "discourse/admin/components/admin-config-area-empty-list";
import AdminFilterSelect from "discourse/admin/components/admin-filter-select";
import AdminSectionLandingItem from "discourse/admin/components/admin-section-landing-item";
import AdminSectionLandingWrapper from "discourse/admin/components/admin-section-landing-wrapper";
import DashboardDateRange from "discourse/admin/components/dashboard/date-range";
import {
  adminPageRoute,
  transitionToAdminPage,
} from "discourse/admin/lib/admin-detail-routes";
import {
  calculatePresetStartDate,
  PERIOD_CUSTOM,
  PERIOD_LAST_7_DAYS,
} from "discourse/admin/lib/dashboard-date-range";
import BackButton from "discourse/components/back-button";
import Form from "discourse/components/form";
import { ajax } from "discourse/lib/ajax";
import { popupAjaxError } from "discourse/lib/ajax-error";
import { AUTO_GROUPS } from "discourse/lib/constants";
import discourseDebounce from "discourse/lib/debounce";
import { INPUT_DELAY } from "discourse/lib/environment";
import legacyPickOne from "discourse/lib/legacy-pick-one";
import { clipboardCopy, escapeExpression } from "discourse/lib/utilities";
import GroupChooser from "discourse/select-kit/components/group-chooser";
import DButton from "discourse/ui-kit/d-button";
import DConditionalLoadingSpinner from "discourse/ui-kit/d-conditional-loading-spinner";
import DFilterControls from "discourse/ui-kit/d-filter-controls";
import DLoadMore from "discourse/ui-kit/d-load-more";
import DMultiSelect from "discourse/ui-kit/d-multi-select";
import DPageSubheader from "discourse/ui-kit/d-page-subheader";
import dAgeWithTooltip from "discourse/ui-kit/helpers/d-age-with-tooltip";
import dConcatClass from "discourse/ui-kit/helpers/d-concat-class";
import dFormatDate from "discourse/ui-kit/helpers/d-format-date";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import dOnResize from "discourse/ui-kit/modifiers/d-on-resize";
import DSelect from "discourse/ui-kit/select/d-select";
import DSelectGroup from "discourse/ui-kit/select/recipes/groups/d-select-group";
import { selectOption } from "discourse/ui-kit/select/select-engine";
import { i18n } from "discourse-i18n";

const CLIENT_PRESETS = {
  codex: {
    name: "Codex",
    client_id: "codex",
    redirect_uris: "http://127.0.0.1/callback",
  },
  chatgpt: {
    name: "ChatGPT",
    client_id: "https://chatgpt.com/oauth/client.json",
    redirect_uris: "https://chatgpt.com/connector_platform_oauth_redirect",
  },
  claude_code: {
    name: "Claude Code",
    client_id: "claude-code",
    redirect_uris: "http://localhost:8080/callback",
  },
  mcp_inspector: {
    name: "MCP Inspector",
    client_id: "mcp-inspector",
    redirect_uris:
      "http://localhost:6274/oauth/callback\nhttp://127.0.0.1:6276/oauth/callback",
  },
  visual_studio_code: {
    name: "Visual Studio Code",
    client_id: "visual-studio-code",
    redirect_uris: "http://127.0.0.1:33418\nhttps://vscode.dev/redirect",
  },
  custom: { name: "", client_id: "", redirect_uris: "" },
};

/**
 * Reads the ids of the held scope records, which the select holds by id.
 *
 * @param {Array<{id: string}>|null} records - The scope records the field holds.
 * @returns {string[]} Their ids.
 */
function recordIds(records) {
  return (records || []).map((record) => record.id);
}

function listValue(value) {
  return Array.isArray(value) ? value.join(", ") : value || "";
}

function normalizeList(value) {
  if (Array.isArray(value)) {
    return value;
  }

  return (value || "")
    .split("\n")
    .map((item) => item.trim())
    .filter(Boolean);
}

function mcpValue(group, value) {
  return i18n(`admin.config.mcp.values.${group}.${value}`);
}

export default class AdminMcp extends Component {
  @service a11y;
  @service dialog;
  @service router;
  @service site;
  @service siteSettings;
  @service toasts;

  @tracked primitiveFilter = "";
  @tracked primitiveGroupBy = "scope";
  @tracked selectedPrimitiveGroup = "all";
  @tracked primitiveRisk = "all";
  @tracked primitiveState = "all";
  @tracked primitiveEnabledStates;
  @tracked authorizationFilter = "";
  @tracked clientFilter = "";
  @tracked activityCustomEndDate;
  @tracked activityCustomStartDate;
  @tracked activityFilter = "";
  @tracked activityOutcome = "all";
  @tracked activityPeriod = PERIOD_LAST_7_DAYS;
  @tracked primitiveFormApi;
  @tracked saving = false;
  @tracked clients;
  @tracked clientRecord;
  @tracked clientEditData;
  @tracked clientNextCursor;
  @tracked clientLoading = false;
  @tracked selectedClientPresetId;
  @tracked primitiveRecords;
  @tracked updatingPrimitiveId;
  @tracked authorizations;
  @tracked authorizationNextCursor;
  @tracked authorizationLoading = false;
  @tracked activity;
  @tracked activityMetrics;
  @tracked activityNextCursor;
  @tracked activityLoading = false;
  @tracked accessRules;
  @tracked accessFormData;
  @tracked editingAccessRule;

  primitiveFilterFormData = {
    primitiveFilter: "",
    primitiveGroupBy: "scope",
    primitiveRisk: "all",
    primitiveState: "all",
  };
  primitiveFormData;
  clientFilterFormData = { clientFilter: "" };
  authorizationFilterFormData = { authorizationFilter: "" };
  activityFilterFormData = {
    activityFilter: "",
    activityOutcome: "all",
  };
  clientPresetIds = Object.keys(CLIENT_PRESETS);
  clientRequestId = 0;
  authorizationRequestId = 0;
  activityRequestId = 0;

  #clientFormApi;

  constructor() {
    super(...arguments);
    const model = this.args.model || {};
    this.clients = model.clients || model.oauth_clients;
    this.clientNextCursor = model.meta?.next_cursor;
    this.clientRecord = model.client;
    if (this.args.section === "client-edit") {
      this.clientEditData = {
        name: model.client.name,
        redirect_uris: model.client.redirect_uris.join("\n"),
      };
    }
    this.primitiveRecords = model.primitives;
    this.primitiveFormData = this.primitives.reduce((data, primitive) => {
      data[this.primitiveFieldName(primitive)] = Boolean(primitive.enabled);
      return data;
    }, {});
    this.primitiveEnabledStates = new Map(
      (model.primitives || []).map((primitive) => [
        primitive.id,
        Boolean(primitive.enabled),
      ])
    );
    this.authorizations = model.authorizations;
    this.authorizationNextCursor = model.meta?.next_cursor;
    this.activity = model.activity || model.events;
    this.activityMetrics = model.metrics;
    this.activityNextCursor = model.meta?.next_cursor;
    this.accessRules = model.access_rules || [];
    if (this.args.section === "access-new") {
      this.accessFormData = {
        group_ids: [],
        scopes: this.accessScopeSelections([]),
      };
    } else if (this.args.section === "access-edit") {
      this.editingAccessRule = model.access_rule;
      this.accessFormData = {
        group_ids: [model.access_rule.group_id.toString()],
        scopes: this.accessScopeSelections(model.access_rule.scopes),
      };
    }
  }

  get model() {
    return this.args.model || {};
  }

  get accessRoute() {
    return this.#pageRoute("adminConfig.mcp.access");
  }

  get accessNewRoute() {
    return this.#pageRoute("adminConfig.mcp.access.new").route;
  }

  get accessEditRoute() {
    return this.#pageRoute("adminConfig.mcp.access.edit").route;
  }

  get clientsRoute() {
    return this.#pageRoute("adminConfig.mcp.clients");
  }

  get clientNewRoute() {
    return this.#pageRoute("adminConfig.mcp.clients.new").route;
  }

  get clientRoute() {
    return this.#pageRoute("adminConfig.mcp.clients.show").route;
  }

  get clientEditRoute() {
    return this.#pageRoute("adminConfig.mcp.clients.edit").route;
  }

  get groupOptions() {
    return (this.site.groups || [])
      .filter(
        (group) =>
          group.id !== AUTO_GROUPS.anonymous_users.id &&
          group.id !== AUTO_GROUPS.everyone.id
      )
      .map((group) => ({
        id: group.id.toString(),
        name: group.name,
        full_name: group.full_name,
      }));
  }

  get primitives() {
    return this.primitiveRecords || this.model.primitives || [];
  }

  get catalog() {
    return this.model.catalog || {};
  }

  get metrics() {
    return this.activityMetrics || this.model.metrics || {};
  }

  get activityEndDate() {
    return this.activityCustomEndDate ?? moment().endOf("day").toDate();
  }

  get activityStartDate() {
    return (
      this.activityCustomStartDate ??
      calculatePresetStartDate(this.activityPeriod)
    );
  }

  get hasActivity() {
    return Boolean(this.activity?.length);
  }

  get hasP95Latency() {
    return Number.isFinite(this.metrics.p95_latency_ms);
  }

  get setupChecklist() {
    return this.model.setup_checklist || [];
  }

  get showSetupChecklist() {
    return this.setupChecklist.some((item) => !item.complete);
  }

  get warnings() {
    return this.model.warnings || [];
  }

  get client() {
    return this.clientRecord || this.model.client || this.model;
  }

  get clientManagementLabel() {
    if (this.client.admin_managed) {
      return "admin.config.mcp.clients.manual";
    }

    return this.client.registration_type === "dcr"
      ? "admin.config.mcp.clients.dynamic"
      : "admin.config.mcp.clients.automatic";
  }

  get clientManagementDescription() {
    if (this.client.admin_managed) {
      return "admin.config.mcp.clients.manual_description";
    }

    return this.client.registration_type === "dcr"
      ? "admin.config.mcp.clients.dynamic_description"
      : "admin.config.mcp.clients.automatic_description";
  }

  get filteredPrimitives() {
    const filter = (this.primitiveFilter || "").trim().toLowerCase();

    return this.primitives.filter((primitive) => {
      const matchesText =
        !filter ||
        [
          primitive.id,
          primitive.name,
          primitive.title,
          primitive.description,
          primitive.provider,
          ...(primitive.required_scopes || []),
        ]
          .filter(Boolean)
          .join(" ")
          .toLowerCase()
          .includes(filter);
      const matchesGroup =
        this.selectedPrimitiveGroup === "all" ||
        this.primitiveGroupValues(primitive).includes(
          this.selectedPrimitiveGroup
        );
      const matchesRisk =
        this.primitiveRisk === "all" || primitive.risk === this.primitiveRisk;
      const matchesState =
        this.primitiveState === "all" ||
        (this.primitiveState === "enabled" && primitive.enabled) ||
        (this.primitiveState === "disabled" && !primitive.enabled) ||
        (this.primitiveState === "unavailable" && !primitive.available) ||
        (this.primitiveState === "blocked" && primitive.emergency_blocked);

      return matchesText && matchesGroup && matchesRisk && matchesState;
    });
  }

  get primitiveProviders() {
    return [
      ...new Set(
        this.primitives.map((primitive) => primitive.provider).filter(Boolean)
      ),
    ];
  }

  get primitiveKinds() {
    return [
      ...new Set(
        this.primitives.map((primitive) => primitive.kind).filter(Boolean)
      ),
    ];
  }

  get primitiveRiskOptions() {
    return [
      "all",
      ...new Set(
        this.primitives.map((primitive) => primitive.risk).filter(Boolean)
      ),
    ].map((id) => ({ id, name: mcpValue("primitive_risk", id) }));
  }

  get primitiveStateOptions() {
    return ["all", "enabled", "disabled", "unavailable", "blocked"].map(
      (id) => ({ id, name: mcpValue("primitive_state", id) })
    );
  }

  get primitiveGroupByOptions() {
    return ["scope", "provider", "kind"].map((id) => ({
      id,
      name: i18n(`admin.config.mcp.primitives.group_by_options.${id}`),
    }));
  }

  get primitiveGroupIds() {
    switch (this.primitiveGroupBy) {
      case "provider":
        return this.primitiveProviders;
      case "kind":
        return this.primitiveKinds;
      default:
        return this.scopeOptions
          .filter((scope) => scope.primitiveCount > 0)
          .map((scope) => scope.id);
    }
  }

  get primitiveGroups() {
    return ["all", ...this.primitiveGroupIds].map((id) => {
      const primitives =
        id === "all"
          ? this.primitives
          : this.primitives.filter((primitive) =>
              this.primitiveGroupValues(primitive).includes(id)
            );

      return {
        id,
        label:
          id === "all"
            ? i18n("admin.config.mcp.primitives.all_primitives")
            : this.primitiveGroupLabel(id),
        enabled: primitives.filter((primitive) =>
          this.primitiveEnabledStates.get(primitive.id)
        ).length,
        total: primitives.length,
      };
    });
  }

  get selectedPrimitiveGroupDetails() {
    return (
      this.primitiveGroups.find(
        (group) => group.id === this.selectedPrimitiveGroup
      ) || this.primitiveGroups[0]
    );
  }

  get scopeOptions() {
    const counts = new Map();
    this.primitives.forEach((primitive) => {
      (primitive.required_scopes || []).forEach((scope) => {
        counts.set(scope, (counts.get(scope) || 0) + 1);
      });
    });

    const scopes = this.model.available_scopes || [...counts.keys()];
    return scopes.map((scope) => ({
      id: scope,
      name: scope,
      primitiveCount: counts.get(scope) || 0,
      preventRemoval: scope === this.model.initial_scope,
    }));
  }

  /**
   * The scopes the select offers, each described by how many primitives it grants.
   *
   * @returns {Array<object>} One option per scope.
   */
  get scopeChoices() {
    return this.scopeOptions.map((scope) =>
      selectOption(scope, {
        description: i18n("admin.config.mcp.access.scope_primitives", {
          count: scope.primitiveCount,
        }),
      })
    );
  }

  /**
   * The scope every connection needs, which can't be removed from a group's list.
   *
   * @returns {string[]} The initial scope's id, or nothing when the server sends none.
   */
  get lockedScopes() {
    return this.model.initial_scope ? [this.model.initial_scope] : [];
  }

  get groupChooserOptions() {
    return { maximum: 1 };
  }

  get availableAccessGroups() {
    const usedGroupIds = new Set(
      this.accessRules.map((rule) => rule.group_id.toString())
    );
    return this.groupOptions.filter((group) => !usedGroupIds.has(group.id));
  }

  get newClientFormData() {
    return { ...CLIENT_PRESETS[this.selectedClientPresetId] };
  }

  get hasPrimitiveChanges() {
    return this.primitives.some(
      (primitive) =>
        this.primitiveEnabledStates.get(primitive.id) !==
        Boolean(primitive.enabled)
    );
  }

  get clientRecords() {
    return this.clients || this.model.clients || this.model.oauth_clients || [];
  }

  get hasClients() {
    return this.clientRecords.length > 0 || this.clientFilter.trim().length > 0;
  }

  get filteredClients() {
    return this.clientRecords;
  }

  get filteredAuthorizations() {
    return this.authorizations || this.model.authorizations || [];
  }

  get canLoadMoreClients() {
    return Boolean(this.clientNextCursor);
  }

  get canLoadMoreAuthorizations() {
    return Boolean(this.authorizationNextCursor);
  }

  get activityOutcomeOptions() {
    return ["all", "success", "error", "rate_limited"].map((id) => ({
      id,
      name: mcpValue("activity_outcome", id),
    }));
  }

  get activityOutcomeDropdownOptions() {
    return this.activityOutcomeOptions.map(({ id, name }) => ({
      value: id,
      label: name,
    }));
  }

  get hasPrimitiveFilters() {
    return this.primitiveRisk !== "all" || this.primitiveState !== "all";
  }

  // Today's page mentions a filter even without one.
  get authorizationsEmptyText() {
    const filtered =
      !this.siteSettings.admin_new_navigation || this.authorizationFilter;
    return i18n(
      filtered
        ? "admin.config.mcp.authorizations.empty"
        : "admin.config.mcp.authorizations.none"
    );
  }

  // The period is always set; only a search or an outcome narrows it.
  get activityEmptyText() {
    const filtered =
      !this.siteSettings.admin_new_navigation ||
      this.activityFilter ||
      this.activityOutcome !== "all";
    return i18n(
      filtered
        ? "admin.config.mcp.activity.empty"
        : "admin.config.mcp.activity.none"
    );
  }

  get canLoadMoreActivity() {
    return Boolean(this.activityNextCursor);
  }

  accessScopeSelections(scopes) {
    const scopeIds = new Set(scopes || []);
    if (this.model.initial_scope) {
      scopeIds.add(this.model.initial_scope);
    }
    return this.scopeSelections([...scopeIds]);
  }

  scopeSelections(scopes) {
    const options = new Map(
      this.scopeOptions.map((option) => [option.id, option])
    );
    return (scopes || []).map(
      (scope) =>
        options.get(scope) || {
          id: scope,
          name: scope,
          primitiveCount: 0,
        }
    );
  }

  primitiveFieldName(primitive) {
    return primitive.field_name;
  }

  primitiveGroupValues(primitive) {
    switch (this.primitiveGroupBy) {
      case "provider":
        return primitive.provider ? [primitive.provider] : [];
      case "kind":
        return primitive.kind ? [primitive.kind] : [];
      default:
        return primitive.required_scopes || [];
    }
  }

  primitiveGroupLabel(id) {
    return this.primitiveGroupBy === "kind"
      ? mcpValue("primitive_kind", id)
      : id;
  }

  announcePrimitiveResults() {
    this.a11y.announce(
      i18n("admin.config.mcp.primitives.results_count", {
        visible: this.filteredPrimitives.length,
        total: this.primitives.length,
      }),
      "polite"
    );
  }

  /**
   * Stores the picked scopes. The field holds scope records, so the ids the select also hands
   * over are not needed.
   *
   * @param {Function} set - The form field's setter.
   * @param {string[]} _ids - The picked scope ids.
   * @param {Array<object>} scopes - The picked scope records.
   */
  @action
  setScopes(set, _ids, scopes) {
    set(scopes);
  }

  @action
  async loadScopeOptions(filter) {
    const query = filter.trim().toLowerCase();
    return this.scopeOptions.filter((scope) =>
      scope.name.toLowerCase().includes(query)
    );
  }

  @action
  updateFilter(name, value) {
    switch (name) {
      case "primitiveFilter":
        this.selectedPrimitiveGroup = "all";
        this.primitiveFilter = value || "";
        this.announcePrimitiveResults();
        break;
      case "primitiveGroupBy":
        this.primitiveGroupBy = value;
        this.selectedPrimitiveGroup = "all";
        this.announcePrimitiveResults();
        break;
      case "primitiveRisk":
        this.primitiveRisk = value;
        this.announcePrimitiveResults();
        break;
      case "primitiveState":
        this.primitiveState = value;
        this.announcePrimitiveResults();
        break;
      case "clientFilter":
        this.clientFilter = value || "";
        discourseDebounce(this, this.reloadClients, INPUT_DELAY);
        break;
      case "authorizationFilter":
        this.authorizationFilter = value || "";
        discourseDebounce(this, this.reloadAuthorizations, INPUT_DELAY);
        break;
      case "activityFilter":
        this.activityFilter = value || "";
        discourseDebounce(this, this.reloadActivity, INPUT_DELAY);
        break;
      case "activityOutcome":
        this.activityOutcome = value;
        discourseDebounce(this, this.reloadActivity, 0);
        break;
    }
  }

  @action
  updateTextFilter(name, event) {
    this.updateFilter(name, event.target.value);
  }

  // The grouping stays, as it isn't a filter.
  @action
  resetPrimitiveFilters() {
    this.primitiveRisk = "all";
    this.primitiveState = "all";
    this.updateFilter("primitiveFilter", "");
  }

  @action
  resetActivityFilters() {
    this.updateFilter("activityOutcome", "all");
    this.updateFilter("activityFilter", "");
  }

  @action
  registerPrimitiveForm(api) {
    this.primitiveFormApi = api;
  }

  @action
  shouldConfirmPrimitiveChanges() {
    return this.hasPrimitiveChanges;
  }

  @action
  positionPrimitiveActions([entry]) {
    const sectionElement = entry.target.closest(
      ".admin-mcp__primitives-section"
    );
    const formElement = sectionElement?.querySelector(
      ".admin-mcp__primitive-selection-form"
    );
    const actionsElement = formElement?.querySelector(".form-kit__actions");

    if (!formElement || !actionsElement) {
      return;
    }

    const { width } = formElement.getBoundingClientRect();
    const { height } = actionsElement.getBoundingClientRect();
    actionsElement.style.width = `${width}px`;
    formElement.style.setProperty(
      "--mcp-primitive-actions-height",
      `${height}px`
    );
  }

  @action
  selectPrimitiveGroup(groupId) {
    this.selectedPrimitiveGroup = groupId;
    this.announcePrimitiveResults();
  }

  @action
  updatePrimitiveEnabled(primitive, event) {
    const enabled = event.target.checked;
    const states = new Map(this.primitiveEnabledStates);
    states.set(primitive.id, enabled);
    this.primitiveEnabledStates = states;
  }

  @action
  selectVisiblePrimitives(enabled) {
    const states = new Map(this.primitiveEnabledStates);
    this.filteredPrimitives.forEach((primitive) => {
      this.primitiveFormApi?.set(this.primitiveFieldName(primitive), enabled);
      states.set(primitive.id, enabled);
    });
    this.primitiveEnabledStates = states;
  }

  @action
  async saveAccessRule(data) {
    const groupId = this.editingAccessRule?.group_id || data.group_ids?.[0];
    this.saving = true;
    try {
      const result = await ajax(`/admin/mcp/access/${groupId}.json`, {
        type: "PUT",
        data: {
          scopes: (data.scopes || []).map((scope) => scope.id),
        },
      });
      this.accessRules = result.access_rules;
      this.model.access_rules = result.access_rules;
      this.toasts.success({
        duration: "short",
        data: { message: i18n("admin.config.mcp.access.saved") },
      });
      this.#transitionTo("adminConfig.mcp.access");
    } catch (error) {
      popupAjaxError(error);
    } finally {
      this.saving = false;
    }
  }

  @action
  deleteAccessRule(rule) {
    this.dialog.confirm({
      message: i18n("admin.config.mcp.access.confirm_delete", {
        group: rule.group_name,
      }),
      didConfirm: async () => {
        try {
          await ajax(`/admin/mcp/access/${rule.group_id}.json`, {
            type: "DELETE",
          });
          this.accessRules = this.accessRules.filter(
            (item) => item.group_id !== rule.group_id
          );
        } catch (error) {
          popupAjaxError(error);
        }
      },
    });
  }

  @action
  async savePrimitives(data) {
    this.saving = true;
    try {
      const enabledPrimitives = Object.entries(data)
        .filter(([, enabled]) => enabled)
        .map(
          ([field]) =>
            this.primitives.find((primitive) => primitive.field_name === field)
              ?.id
        )
        .filter(Boolean);
      await ajax("/admin/mcp/capabilities.json", {
        type: "PUT",
        data: { primitive_ids: enabledPrimitives },
      });
      const enabledPrimitiveIds = new Set(enabledPrimitives);
      this.primitiveRecords = this.primitives.map((primitive) => ({
        ...primitive,
        enabled: enabledPrimitiveIds.has(primitive.id),
      }));
      this.toasts.success({
        duration: "short",
        data: { message: i18n("admin.config.mcp.primitives_saved") },
      });
    } catch (error) {
      popupAjaxError(error);
    } finally {
      this.saving = false;
    }
  }

  @action
  togglePrimitiveEmergencyBlock(primitive) {
    const blocked = !primitive.emergency_blocked;
    const updateBlock = () => this.#setPrimitiveBlocked(primitive, blocked);

    if (blocked) {
      this.dialog.confirm({
        message: i18n("admin.config.mcp.confirm_emergency_block", {
          name: primitive.title || primitive.name,
        }),
        didConfirm: updateBlock,
      });
    } else {
      updateBlock();
    }
  }

  @action
  copyEndpoint() {
    if (clipboardCopy(this.model.endpoint)) {
      this.toasts.success({
        duration: "short",
        data: { message: i18n("admin.config.mcp.endpoint_copied") },
      });
    }
  }

  @action
  async createClient(data) {
    this.saving = true;
    try {
      const result = await ajax("/admin/mcp/clients.json", {
        type: "POST",
        data: {
          client: {
            name: data.name,
            client_id: data.client_id,
            redirect_uris: normalizeList(data.redirect_uris),
          },
        },
      });
      this.toasts.success({
        duration: "short",
        data: { message: i18n("admin.config.mcp.clients.created") },
      });
      this.#transitionTo("adminConfig.mcp.clients.show", result.client.id);
    } catch (error) {
      popupAjaxError(error);
    } finally {
      this.saving = false;
    }
  }

  @action
  cancelClientEdit() {
    this.#transitionTo("adminConfig.mcp.clients.show", this.client.id);
  }

  @action
  registerClientForm(api) {
    this.#clientFormApi = api;
  }

  @action
  async updateClient(data) {
    this.saving = true;
    try {
      const client = {};
      if (data.name !== this.clientEditData.name) {
        client.name = data.name;
      }
      const redirectUris = normalizeList(data.redirect_uris);
      if (
        redirectUris.join("\n") !==
        normalizeList(this.clientEditData.redirect_uris).join("\n")
      ) {
        client.redirect_uris = redirectUris;
      }
      if (Object.keys(client).length) {
        await ajax(`/admin/mcp/clients/${this.client.id}.json`, {
          type: "PUT",
          data: { client },
        });
      }
      this.#clientFormApi.commit();
      this.#transitionTo("adminConfig.mcp.clients.show", this.client.id);
      this.toasts.success({
        duration: "short",
        data: { message: i18n("admin.config.mcp.clients.updated") },
      });
    } catch (error) {
      popupAjaxError(error);
    } finally {
      this.saving = false;
    }
  }

  @action
  resetClientPreset() {
    this.selectedClientPresetId = null;
  }

  @action
  selectClientPreset(preset) {
    this.selectedClientPresetId = preset;
  }

  @action
  async toggleClientBlock(client) {
    const blocked = !client.blocked;
    const updateBlock = () =>
      ajax(`/admin/mcp/clients/${client.id}/block.json`, {
        type: "PUT",
        data: { blocked },
      }).then((result) => {
        const updatedClient = result.client || {
          ...client,
          blocked,
          trust_state: blocked ? "blocked" : "approved",
        };
        this.clientRecord = updatedClient;
        this.clients = this.clients?.map((item) =>
          item.id === client.id ? updatedClient : item
        );
      });

    if (blocked) {
      this.dialog.confirm({
        message: i18n("admin.config.mcp.confirm_block_client", {
          name: escapeExpression(client.name),
        }),
        didConfirm: updateBlock,
      });
    } else {
      await updateBlock().catch(popupAjaxError);
    }
  }

  @action
  async refreshClient(client) {
    try {
      const result = await ajax(
        `/admin/mcp/clients/${client.id}/refresh.json`,
        {
          type: "POST",
        }
      );
      const updatedClient = result.client || result;
      this.clientRecord = updatedClient;
      this.clients = this.clients?.map((item) =>
        item.id === client.id ? updatedClient : item
      );
    } catch (error) {
      popupAjaxError(error);
    }
  }

  @action
  revokeAuthorization(authorization) {
    this.dialog.confirm({
      message: i18n("admin.config.mcp.confirm_revoke_authorization", {
        name: escapeExpression(authorization.client_name),
      }),
      didConfirm: async () => {
        try {
          await ajax(`/admin/mcp/authorizations/${authorization.id}.json`, {
            type: "DELETE",
          });
          this.authorizations = this.authorizations.map((item) =>
            item.id === authorization.id ? { ...item, status: "revoked" } : item
          );
        } catch (error) {
          popupAjaxError(error);
        }
      },
    });
  }

  @action
  reloadClients() {
    return this.loadClients({ append: false });
  }

  @action
  loadMoreClients() {
    if (!this.canLoadMoreClients || this.clientLoading) {
      return;
    }

    return this.loadClients({ append: true });
  }

  async loadClients({ append }) {
    const cursor = append ? this.clientNextCursor : null;
    const requestId = this.clientRequestId + 1;
    this.clientRequestId = requestId;
    this.clientLoading = true;

    try {
      const result = await ajax("/admin/mcp/clients.json", {
        data: this.recordRequestData(this.clientFilter, cursor),
      });
      if (requestId !== this.clientRequestId) {
        return;
      }

      const clients = result.clients || [];
      this.clients = append ? [...this.clientRecords, ...clients] : clients;
      this.clientNextCursor =
        result.meta?.next_cursor || result.next_cursor || null;
    } catch (error) {
      if (requestId === this.clientRequestId) {
        popupAjaxError(error);
      }
    } finally {
      if (requestId === this.clientRequestId) {
        this.clientLoading = false;
      }
    }
  }

  @action
  reloadAuthorizations() {
    return this.loadAuthorizations({ append: false });
  }

  @action
  loadMoreAuthorizations() {
    if (!this.canLoadMoreAuthorizations || this.authorizationLoading) {
      return;
    }

    return this.loadAuthorizations({ append: true });
  }

  async loadAuthorizations({ append }) {
    const cursor = append ? this.authorizationNextCursor : null;
    const requestId = this.authorizationRequestId + 1;
    this.authorizationRequestId = requestId;
    this.authorizationLoading = true;

    try {
      const result = await ajax("/admin/mcp/authorizations.json", {
        data: this.recordRequestData(this.authorizationFilter, cursor),
      });
      if (requestId !== this.authorizationRequestId) {
        return;
      }

      const authorizations = result.authorizations || [];
      this.authorizations = append
        ? [...this.filteredAuthorizations, ...authorizations]
        : authorizations;
      this.authorizationNextCursor =
        result.meta?.next_cursor || result.next_cursor || null;
    } catch (error) {
      if (requestId === this.authorizationRequestId) {
        popupAjaxError(error);
      }
    } finally {
      if (requestId === this.authorizationRequestId) {
        this.authorizationLoading = false;
      }
    }
  }

  recordRequestData(filter, cursor) {
    const data = {};
    const normalizedFilter = filter.trim();
    if (normalizedFilter) {
      data.filter = normalizedFilter;
    }
    if (cursor) {
      data.cursor = cursor;
    }
    return data;
  }

  @action
  reloadActivity() {
    return this.loadActivity({ append: false });
  }

  @action
  setActivityCustomDateRange(startDate, endDate) {
    this.activityCustomStartDate = startDate;
    this.activityCustomEndDate = endDate;
    this.activityPeriod = PERIOD_CUSTOM;
    return this.reloadActivity();
  }

  @action
  setActivityPeriod(period) {
    this.activityCustomStartDate = null;
    this.activityCustomEndDate = null;
    this.activityPeriod = period;
    return this.reloadActivity();
  }

  @action
  loadMoreActivity() {
    if (!this.canLoadMoreActivity || this.activityLoading) {
      return;
    }

    return this.loadActivity({ append: true });
  }

  async loadActivity({ append }) {
    const cursor = append ? this.activityNextCursor : null;
    const requestId = this.activityRequestId + 1;
    this.activityRequestId = requestId;
    this.activityLoading = true;

    try {
      const result = await ajax("/admin/mcp/activity.json", {
        data: this.activityRequestData(cursor),
      });
      if (requestId !== this.activityRequestId) {
        return;
      }

      const activity = result.activity || result.events || [];
      this.activity = append ? [...this.activity, ...activity] : activity;
      this.activityNextCursor = result.meta?.next_cursor || result.next_cursor;
      this.activityMetrics = result.metrics || this.activityMetrics;
    } catch (error) {
      if (requestId === this.activityRequestId) {
        popupAjaxError(error);
      }
    } finally {
      if (requestId === this.activityRequestId) {
        this.activityLoading = false;
      }
    }
  }

  activityRequestData(cursor) {
    const data = {};
    const filter = this.activityFilter.trim();
    if (filter) {
      data.filter = filter;
    }
    if (this.activityOutcome !== "all") {
      data.outcome = this.activityOutcome;
    }
    data.start_date = moment(this.activityStartDate).format("YYYY-MM-DD");
    data.end_date = moment(this.activityEndDate).format("YYYY-MM-DD");
    if (cursor) {
      data.cursor = cursor;
    }
    return data;
  }

  #pageRoute(routeName, ...models) {
    return adminPageRoute(routeName, models, this.siteSettings);
  }

  #transitionTo(routeName, ...models) {
    return transitionToAdminPage(
      this.router,
      this.siteSettings,
      routeName,
      ...models
    );
  }

  async #setPrimitiveBlocked(primitive, blocked) {
    this.updatingPrimitiveId = primitive.id;
    try {
      await ajax("/admin/mcp/capabilities/emergency-block.json", {
        type: "PUT",
        data: { primitive_id: primitive.id, blocked },
      });
      this.primitiveRecords = this.primitiveRecords.map((item) =>
        item.id === primitive.id
          ? { ...item, emergency_blocked: blocked }
          : item
      );
      this.toasts.success({
        duration: "short",
        data: {
          message: i18n(
            blocked
              ? "admin.config.mcp.primitive_blocked"
              : "admin.config.mcp.primitive_unblocked",
            { name: primitive.title || primitive.name }
          ),
        },
      });
    } catch (error) {
      popupAjaxError(error);
    } finally {
      this.updatingPrimitiveId = null;
    }
  }

  <template>
    {{#if (eq @section "overview")}}
      <DPageSubheader
        @descriptionLabel={{i18n "admin.config.mcp.overview.description"}}
        @titleLabel={{i18n "admin.config.mcp.overview.title"}}
      />
      <div class="admin-mcp__overview-grid">
        <AdminConfigAreaCard
          class="admin-mcp__endpoint-card"
          @heading="admin.config.mcp.overview.endpoint_title"
        >
          <:content>
            <div class="admin-mcp__endpoint">
              <code>{{@model.endpoint}}</code>
              <DButton
                class="btn-transparent"
                @action={{this.copyEndpoint}}
                @icon="copy"
                @title="admin.config.mcp.copy_endpoint"
              />
            </div>
            <dl class="admin-mcp__summary-list">
              <div><dt>{{i18n "admin.config.mcp.overview.protocol"}}</dt><dd
                >{{@model.protocol_version}}</dd></div>
              <div><dt>{{i18n
                    "admin.config.mcp.overview.server_version"
                  }}</dt><dd>{{@model.server_version}}</dd></div>
              <div><dt>{{i18n "admin.config.mcp.overview.status"}}</dt><dd
                >{{mcpValue "server_status" @model.status}}</dd></div>
            </dl>
          </:content>
        </AdminConfigAreaCard>

        <AdminConfigAreaCard @heading="admin.config.mcp.overview.catalog_title">
          <:content>
            <dl class="admin-mcp__metric-grid">
              <div><dt>{{i18n "admin.config.mcp.overview.tools"}}</dt><dd
                >{{this.catalog.tools}}</dd></div>
              <div><dt>{{i18n "admin.config.mcp.overview.resources"}}</dt><dd
                >{{this.catalog.resources}}</dd></div>
              <div><dt>{{i18n "admin.config.mcp.overview.prompts"}}</dt><dd
                >{{this.catalog.prompts}}</dd></div>
              <div><dt>{{i18n "admin.config.mcp.overview.schema_size"}}</dt><dd
                >{{i18n
                    "admin.config.mcp.overview.schema_size_value"
                    bytes=this.catalog.schema_bytes
                  }}</dd></div>
            </dl>
          </:content>
        </AdminConfigAreaCard>

        <AdminConfigAreaCard
          class="admin-mcp__usage"
          @heading="admin.config.mcp.overview.activity_title"
        >
          <:content>
            <dl class="admin-mcp__metric-grid">
              <div><dt>{{i18n
                    "admin.config.mcp.overview.approved_oauth_clients"
                  }}</dt><dd>{{this.metrics.approved_oauth_clients}}</dd></div>
              <div><dt>{{i18n
                    "admin.config.mcp.overview.authorizations"
                  }}</dt><dd>{{this.metrics.authorizations}}</dd></div>
              <div><dt>{{i18n "admin.config.mcp.overview.tokens"}}</dt><dd
                >{{this.metrics.tokens}}</dd></div>
              <div><dt>{{i18n "admin.config.mcp.overview.errors"}}</dt><dd
                >{{this.metrics.errors}}</dd></div>
            </dl>
          </:content>
        </AdminConfigAreaCard>

        {{#if this.showSetupChecklist}}
          <AdminConfigAreaCard
            class="admin-mcp__setup"
            @heading="admin.config.mcp.overview.setup_title"
          >
            <:content>
              <ol class="admin-mcp__checklist">
                {{#each this.setupChecklist as |item|}}
                  <li class={{if item.complete "is-complete"}}>
                    {{dIcon (if item.complete "circle-check" "circle")}}
                    <span>{{item.label}}</span>
                  </li>
                {{/each}}
              </ol>
            </:content>
          </AdminConfigAreaCard>
        {{/if}}
      </div>

      {{#if this.warnings.length}}
        <section
          aria-labelledby="mcp-warnings-title"
          class="admin-mcp__warnings"
        >
          <h2 id="mcp-warnings-title">{{i18n
              "admin.config.mcp.overview.warnings_title"
            }}</h2>
          <ul>
            {{#each this.warnings as |warning|}}<li>{{warning}}</li>{{/each}}
          </ul>
        </section>
      {{/if}}
    {{else if (eq @section "access")}}
      <section class="admin-mcp__access-section">
        <DPageSubheader
          @descriptionLabel={{i18n "admin.config.mcp.access.description"}}
          @titleLabel={{i18n "admin.config.mcp.access.title"}}
        >
          <:actions as |actions|>
            <actions.Primary
              @label="admin.config.mcp.access.add"
              @route={{this.accessNewRoute}}
            />
          </:actions>
        </DPageSubheader>

        <table class="d-table admin-mcp__access-table">
          <thead class="d-table__header">
            <tr class="d-table__row">
              <th class="d-table__cell --overview">{{i18n
                  "admin.config.mcp.access.groups"
                }}</th>
              <th class="d-table__cell --detail">{{i18n
                  "admin.config.mcp.access.scopes"
                }}</th>
              <th class="d-table__cell --controls"><span class="sr-only">{{i18n
                    "admin.config.mcp.access.edit"
                  }}</span></th>
              <th class="d-table__cell --controls"><span class="sr-only">{{i18n
                    "admin.config.mcp.access.delete"
                  }}</span></th>
            </tr>
          </thead>
          <tbody class="d-table__body">
            {{#each this.accessRules as |rule|}}
              <tr
                class="d-table__row admin-mcp__access-row"
                data-group-id={{rule.group_id}}
              >
                <td class="d-table__cell --overview">
                  <span
                    class="d-table__overview-name"
                  >{{rule.group_name}}</span>
                  {{#if rule.pre_registered}}
                    <small>{{i18n
                        "admin.config.mcp.access.admins_description"
                      }}</small>
                  {{/if}}
                </td>
                <td class="d-table__cell --detail">
                  <div class="d-table__mobile-label">{{i18n
                      "admin.config.mcp.access.scopes"
                    }}</div>
                  <ul class="admin-mcp__access-scopes">
                    {{#each rule.scopes as |scope|}}<li><code
                        >{{scope}}</code></li>{{/each}}
                  </ul>
                </td>
                <td class="d-table__cell --controls">
                  <DButton
                    class="btn-small admin-mcp__edit-access-rule"
                    @icon="pencil"
                    @label="admin.config.mcp.access.edit"
                    @route={{this.accessEditRoute}}
                    @routeModels={{array rule.group_id}}
                  />
                </td>
                <td class="d-table__cell --controls">
                  {{#if rule.deletable}}
                    <DButton
                      class="btn-danger btn-small admin-mcp__delete-access-rule"
                      @action={{fn this.deleteAccessRule rule}}
                      @icon="trash-can"
                      @title="admin.config.mcp.access.delete"
                    />
                  {{/if}}
                </td>
              </tr>
            {{/each}}
          </tbody>
        </table>
      </section>

    {{else if (or (eq @section "access-new") (eq @section "access-edit"))}}
      <BackButton
        @label="admin.config.mcp.access.back"
        @models={{this.accessRoute.models}}
        @route={{this.accessRoute.route}}
      />
      <AdminConfigAreaCard
        class="admin-mcp__form-card"
        @heading={{if
          this.editingAccessRule
          "admin.config.mcp.access.edit_title"
          "admin.config.mcp.access.new_title"
        }}
      >
        <:content>
          <Form
            class="admin-mcp__access-form"
            @data={{this.accessFormData}}
            @isLoading={{this.saving}}
            @onSubmit={{this.saveAccessRule}}
            as |form|
          >
            {{#if this.editingAccessRule}}
              <div class="form-kit__field">
                <span class="form-kit__label">{{i18n
                    "admin.config.mcp.access.group"
                  }}</span>
                <strong>{{this.editingAccessRule.group_name}}</strong>
              </div>
            {{else}}
              <form.Field
                @name="group_ids"
                @title={{i18n "admin.config.mcp.access.group"}}
                @type="custom"
                @validation="required"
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
                      @onChange={{legacyPickOne field.set}}
                      @options={{this.availableAccessGroups}}
                      @texts={{hash ariaLabel=field.title}}
                      @value={{field.value}}
                    />
                  {{else}}
                    {{! TODO (select-kit-replacement-cleanup) }}
                    <GroupChooser
                      @content={{this.availableAccessGroups}}
                      @onChange={{field.set}}
                      @options={{this.groupChooserOptions}}
                      @value={{field.value}}
                    />
                  {{/if}}
                </field.Control>
              </form.Field>
            {{/if}}
            <form.Field
              @description={{i18n "admin.config.mcp.access.scopes_description"}}
              @format="full"
              @name="scopes"
              @title={{i18n "admin.config.mcp.access.scopes"}}
              @type="custom"
              @validation="required"
              as |field|
            >
              <field.Control>
                {{! TODO (select-kit-replacement-cleanup) }}
                {{#if this.siteSettings.enable_new_select_controls}}
                  <DSelect
                    class="admin-mcp__scope-select"
                    @contentClass="admin-mcp__scope-select-content"
                    @describedBy={{field.describedBy}}
                    @id={{field.id}}
                    @invalid={{if field.error true false}}
                    @lockedValues={{this.lockedScopes}}
                    @multiple={{true}}
                    @onChange={{fn this.setScopes field.set}}
                    @options={{this.scopeChoices}}
                    @texts={{hash
                      ariaLabel=field.title
                      placeholder=(i18n
                        "admin.config.mcp.access.scopes_placeholder"
                      )
                    }}
                    @value={{recordIds field.value}}
                    @valueRecords={{field.value}}
                  />
                {{else}}
                  {{! TODO (select-kit-replacement-cleanup) }}
                  <DMultiSelect
                    class="admin-mcp__scope-select"
                    id={{field.id}}
                    @contentClass="admin-mcp__scope-select-content"
                    @label={{i18n "admin.config.mcp.access.scopes_placeholder"}}
                    @loadFn={{this.loadScopeOptions}}
                    @onChange={{field.set}}
                    @selection={{field.value}}
                  >
                    <:selection as |scope|>{{scope.name}}</:selection>
                    <:result as |scope|>
                      <span class="admin-mcp__scope-option">
                        <span>{{scope.name}}</span>
                        <small>{{i18n
                            "admin.config.mcp.access.scope_primitives"
                            count=scope.primitiveCount
                          }}</small>
                      </span>
                    </:result>
                  </DMultiSelect>
                {{/if}}
              </field.Control>
            </form.Field>
            <div class="admin-mcp__access-form-actions">
              <form.Submit @label="admin.config.mcp.access.save" />
            </div>
          </Form>
        </:content>
      </AdminConfigAreaCard>

    {{else if (eq @section "primitives")}}
      <DPageSubheader
        @descriptionLabel={{i18n "admin.config.mcp.capabilities.description"}}
        @titleLabel={{i18n "admin.config.mcp.capabilities.title"}}
      />
      <div
        class="admin-mcp__primitives-section"
        {{dOnResize this.positionPrimitiveActions}}
      >
        <p class="admin-mcp__primitives-description">{{i18n
            "admin.config.mcp.primitives.picker_description"
          }}</p>
        {{#if this.siteSettings.admin_new_navigation}}
          <DFilterControls
            @additionalFiltersActive={{this.hasPrimitiveFilters}}
            @inputPlaceholder={{i18n
              "admin.config.mcp.primitives.search_placeholder"
            }}
            @onResetFilters={{this.resetPrimitiveFilters}}
            @onTextFilterChange={{fn this.updateTextFilter "primitiveFilter"}}
            @showNoResults={{false}}
          >
            <:inlineFilters>
              <AdminFilterSelect
                @label={{i18n "admin.config.mcp.primitives.group_by"}}
                @onChange={{fn this.updateFilter "primitiveGroupBy"}}
                @options={{this.primitiveGroupByOptions}}
                @value={{this.primitiveGroupBy}}
              />
              <AdminFilterSelect
                class="admin-mcp__filter-impact"
                @active={{not (eq this.primitiveRisk "all")}}
                @label={{i18n "admin.config.mcp.primitives.risk"}}
                @onChange={{fn this.updateFilter "primitiveRisk"}}
                @options={{this.primitiveRiskOptions}}
                @value={{this.primitiveRisk}}
              />
              <AdminFilterSelect
                class="admin-mcp__filter-state"
                @active={{not (eq this.primitiveState "all")}}
                @label={{i18n "admin.config.mcp.primitives.state"}}
                @onChange={{fn this.updateFilter "primitiveState"}}
                @options={{this.primitiveStateOptions}}
                @value={{this.primitiveState}}
              />
            </:inlineFilters>
          </DFilterControls>
        {{else}}
          <Form
            class="admin-mcp__primitive-filters"
            @data={{this.primitiveFilterFormData}}
            @onSet={{this.updateFilter}}
            as |form|
          >
            <form.Field
              class="admin-mcp__filter-search"
              @format="full"
              @name="primitiveFilter"
              @showOptional={{false}}
              @showTitle={{false}}
              @title={{i18n "admin.config.mcp.primitives.search_placeholder"}}
              @type="input"
              as |field|
            >
              <field.Control
                placeholder={{i18n
                  "admin.config.mcp.primitives.search_placeholder"
                }}
              />
            </form.Field>
            <form.Field
              @format="full"
              @name="primitiveGroupBy"
              @showOptional={{false}}
              @showTitle={{false}}
              @title={{i18n "admin.config.mcp.primitives.group_by"}}
              @type="select"
              as |field|
            >
              <field.Control
                aria-label={{i18n "admin.config.mcp.primitives.group_by"}}
                @includeNone={{false}}
                @options={{this.primitiveGroupByOptions}}
                @variant="static"
              />
            </form.Field>
            <form.Field
              class="admin-mcp__filter-impact"
              @format="full"
              @name="primitiveRisk"
              @showOptional={{false}}
              @showTitle={{false}}
              @title={{i18n "admin.config.mcp.primitives.risk"}}
              @type="select"
              as |field|
            >
              <field.Control
                aria-label={{i18n "admin.config.mcp.primitives.risk"}}
                @includeNone={{false}}
                @options={{this.primitiveRiskOptions}}
                @variant="static"
              />
            </form.Field>
            <form.Field
              @format="full"
              @name="primitiveState"
              @showOptional={{false}}
              @showTitle={{false}}
              @title={{i18n "admin.config.mcp.primitives.state"}}
              @type="select"
              as |field|
            >
              <field.Control
                aria-label={{i18n "admin.config.mcp.primitives.state"}}
                @includeNone={{false}}
                @options={{this.primitiveStateOptions}}
                @variant="static"
              />
            </form.Field>
          </Form>
        {{/if}}
        <Form
          class={{dConcatClass
            "admin-mcp__primitive-selection-form"
            (if this.hasPrimitiveChanges "has-floating-actions")
          }}
          @data={{this.primitiveFormData}}
          @isLoading={{this.saving}}
          @onDirtyCheck={{this.shouldConfirmPrimitiveChanges}}
          @onRegisterApi={{this.registerPrimitiveForm}}
          @onSubmit={{this.savePrimitives}}
          as |form|
        >
          <div class="admin-mcp__primitive-browser">
            <nav
              aria-label={{i18n "admin.config.mcp.primitives.groups_label"}}
              class="admin-mcp__primitive-groups"
            >
              <ul class="admin-mcp__primitive-group-list">
                {{#each this.primitiveGroups as |group|}}
                  <li>
                    <button
                      aria-pressed={{eq group.id this.selectedPrimitiveGroup}}
                      class={{dConcatClass
                        "admin-mcp__primitive-group"
                        (if
                          (eq group.id this.selectedPrimitiveGroup)
                          "is-selected"
                        )
                      }}
                      data-primitive-group-id={{group.id}}
                      type="button"
                      {{on "click" (fn this.selectPrimitiveGroup group.id)}}
                    >
                      <span>{{group.label}}</span>
                      <small>{{i18n
                          "admin.config.mcp.primitives.group_count"
                          enabled=group.enabled
                          total=group.total
                        }}</small>
                    </button>
                  </li>
                {{/each}}
              </ul>
            </nav>
            <section
              aria-labelledby="mcp-primitive-group-title"
              class="admin-mcp__primitive-panel"
            >
              <header class="admin-mcp__primitive-panel-header">
                <h3
                  id="mcp-primitive-group-title"
                >{{this.selectedPrimitiveGroupDetails.label}}</h3>
                <p class="admin-mcp__results-count">{{i18n
                    "admin.config.mcp.primitives.results_count"
                    visible=this.filteredPrimitives.length
                    total=this.primitives.length
                  }}</p>
                <div class="admin-mcp__primitive-group-actions">
                  <DButton
                    class="btn-default btn-small"
                    @action={{fn this.selectVisiblePrimitives true}}
                    @label="admin.config.mcp.primitives.enable_visible"
                  />
                  <DButton
                    class="btn-default btn-small"
                    @action={{fn this.selectVisiblePrimitives false}}
                    @label="admin.config.mcp.primitives.disable_visible"
                  />
                </div>
              </header>
              <div class="admin-mcp__primitive-list">
                {{#each this.filteredPrimitives as |primitive|}}
                  <article
                    class="admin-mcp__primitive"
                    data-primitive-id={{primitive.id}}
                  >
                    <form.Field
                      @name={{primitive.field_name}}
                      @showTitle={{false}}
                      @title={{primitive.title}}
                      @type="checkbox"
                      as |field|
                    >
                      <field.Control
                        disabled={{or
                          (not primitive.available)
                          primitive.emergency_blocked
                        }}
                        {{on
                          "change"
                          (fn this.updatePrimitiveEnabled primitive)
                        }}
                      >{{primitive.description}}</field.Control>
                    </form.Field>
                    <dl class="admin-mcp__primitive-meta">
                      <div><dt>{{i18n
                            "admin.config.mcp.primitives.provider"
                          }}</dt><dd>{{primitive.provider}}</dd></div>
                      <div><dt>{{i18n
                            "admin.config.mcp.primitives.kind"
                          }}</dt><dd>{{mcpValue
                            "primitive_kind"
                            primitive.kind
                          }}</dd></div>
                      <div><dt>{{i18n
                            "admin.config.mcp.primitives.risk"
                          }}</dt><dd>{{mcpValue
                            "primitive_risk"
                            primitive.risk
                          }}</dd></div>
                      <div><dt>{{i18n
                            "admin.config.mcp.primitives.scopes"
                          }}</dt><dd>{{listValue
                            primitive.required_scopes
                          }}</dd></div>
                    </dl>
                    {{#unless primitive.available}}<p
                        class="admin-mcp__unavailable"
                      >{{primitive.unavailable_reason}}</p>{{/unless}}
                    {{#if primitive.emergency_blocked}}<p
                        class="admin-mcp__unavailable"
                      >{{i18n
                          "admin.config.mcp.primitives.emergency_blocked"
                        }}</p>{{/if}}
                    <div class="admin-mcp__primitive-actions">
                      <DButton
                        class="btn-transparent btn-small"
                        @action={{fn
                          this.togglePrimitiveEmergencyBlock
                          primitive
                        }}
                        @icon={{if primitive.emergency_blocked "unlock" "ban"}}
                        @isLoading={{eq this.updatingPrimitiveId primitive.id}}
                        @title={{if
                          primitive.emergency_blocked
                          "admin.config.mcp.actions.unblock_primitive"
                          "admin.config.mcp.actions.block_primitive"
                        }}
                      />
                    </div>
                  </article>
                {{else}}
                  <p class="admin-mcp__empty">{{i18n
                      "admin.config.mcp.primitives.no_results"
                    }}</p>
                {{/each}}
              </div>
            </section>
          </div>
          <form.Actions
            class={{if this.hasPrimitiveChanges "is-floating"}}
            {{dOnResize this.positionPrimitiveActions}}
          >
            <form.Submit @label="admin.config.mcp.save_primitives" />
          </form.Actions>
        </Form>
      </div>
    {{else if (eq @section "clients")}}
      <DPageSubheader
        @descriptionLabel={{i18n "admin.config.mcp.clients.description"}}
        @hideHeaderActions={{not this.hasClients}}
        @learnMoreUrl="https://meta.discourse.org/t/connecting-your-apps-to-discourse-mcp-server/411637#p-2033870-connecting-apps-via-oauth-2"
        @titleLabel={{i18n "admin.config.mcp.clients.title"}}
      >
        <:actions as |actions|>
          <actions.Primary
            @label="admin.config.mcp.clients.add"
            @route={{this.clientNewRoute}}
          />
        </:actions>
      </DPageSubheader>
      {{#if this.hasClients}}
        {{#if this.siteSettings.admin_new_navigation}}
          <DFilterControls
            @inputPlaceholder={{i18n
              "admin.config.mcp.clients.search_placeholder"
            }}
            @onResetFilters={{fn this.updateFilter "clientFilter" ""}}
            @onTextFilterChange={{fn this.updateTextFilter "clientFilter"}}
            @showNoResults={{false}}
          />
        {{else}}
          <Form
            class="admin-mcp__table-filter"
            @data={{this.clientFilterFormData}}
            @onSet={{this.updateFilter}}
            as |form|
          >
            <form.Field
              @name="clientFilter"
              @showOptional={{false}}
              @showTitle={{false}}
              @title={{i18n "admin.config.mcp.clients.search_placeholder"}}
              @type="input"
              as |field|
            >
              <field.Control
                placeholder={{i18n
                  "admin.config.mcp.clients.search_placeholder"
                }}
              />
            </form.Field>
          </Form>
        {{/if}}
        <DLoadMore
          class="admin-mcp__load-more"
          @action={{this.loadMoreClients}}
          @enabled={{this.canLoadMoreClients}}
          @isLoading={{this.clientLoading}}
          @rootMargin="0px 0px 250px 0px"
        >
          <table class="d-table admin-mcp__table">
            <thead class="d-table__header"><tr class="d-table__row"><th
                  class="d-table__cell --overview"
                >{{i18n "admin.config.mcp.clients.client"}}</th><th
                  class="d-table__cell --detail"
                >{{i18n "admin.config.mcp.clients.trust"}}</th><th
                  class="d-table__cell --detail"
                >{{i18n "admin.config.mcp.clients.last_seen"}}</th><th
                  class="d-table__cell --detail"
                >{{i18n "admin.config.mcp.clients.authorizations"}}</th><th
                  class="d-table__cell --controls"
                ><span class="sr-only">{{i18n
                      "admin.config.mcp.clients.actions"
                    }}</span></th></tr></thead>
            <tbody class="d-table__body">
              {{#each this.filteredClients as |client|}}
                <tr class="d-table__row">
                  <td class="d-table__cell --overview"><LinkTo
                      class="d-table__overview-link"
                      @model={{client.id}}
                      @route={{this.clientRoute}}
                    ><span
                        class="d-table__overview-name"
                      >{{client.name}}</span><small
                      >{{client.client_id}}</small></LinkTo></td>
                  <td class="d-table__cell --detail"><div
                      class="d-table__mobile-label"
                    >{{i18n "admin.config.mcp.clients.trust"}}</div><span
                      class="admin-mcp__status"
                      data-state={{client.trust_state}}
                    >{{mcpValue "client_trust" client.trust_state}}</span></td>
                  <td class="d-table__cell --detail"><div
                      class="d-table__mobile-label"
                    >{{i18n "admin.config.mcp.clients.last_seen"}}</div>{{#if
                      client.last_seen_at
                    }}{{dAgeWithTooltip
                        client.last_seen_at
                        format="medium"
                      }}{{else}}{{i18n "admin.config.mcp.never"}}{{/if}}</td>
                  <td class="d-table__cell --detail"><div
                      class="d-table__mobile-label"
                    >{{i18n
                        "admin.config.mcp.clients.authorizations"
                      }}</div>{{client.authorization_count}}</td>
                  <td class="d-table__cell --controls"><div
                      class="d-table__mobile-label"
                    >{{i18n "admin.config.mcp.clients.actions"}}</div><div
                      class="d-table__cell-actions"
                    >{{#if (eq client.registration_type "cimd")}}<DButton
                          class="btn-small btn-transparent --primary admin-mcp__refresh-client"
                          @action={{fn this.refreshClient client}}
                          @label="admin.config.mcp.actions.refresh_metadata"
                        />{{/if}}<DButton
                        class={{if
                          client.blocked
                          "btn-small btn-default admin-mcp__toggle-client-block"
                          "btn-small btn-danger admin-mcp__toggle-client-block"
                        }}
                        @action={{fn this.toggleClientBlock client}}
                        @label={{if
                          client.blocked
                          "admin.config.mcp.clients.unblock"
                          "admin.config.mcp.clients.block"
                        }}
                      /></div></td>
                </tr>
              {{else}}
                <tr class="d-table__row"><td
                    class="d-table__cell"
                    colspan="5"
                  >{{i18n "admin.config.mcp.clients.no_results"}}</td></tr>
              {{/each}}
            </tbody>
          </table>
        </DLoadMore>
        <DConditionalLoadingSpinner @condition={{this.clientLoading}} />
      {{else}}
        <AdminConfigAreaEmptyList
          @ctaLabel="admin.config.mcp.clients.add"
          @ctaRoute={{this.clientNewRoute}}
          @emptyLabel="admin.config.mcp.clients.empty"
        />
      {{/if}}
    {{else if (eq @section "client-new")}}
      {{#if this.selectedClientPresetId}}
        <DButton
          class="btn-transparent back-button admin-mcp__change-client-preset"
          @action={{this.resetClientPreset}}
          @icon="chevron-left"
          @label="admin.config.mcp.clients.back_to_presets"
        />
        <AdminConfigAreaCard
          class="admin-mcp__client-form"
          @heading="admin.config.mcp.clients.new_title"
        >
          <:content>
            <p>{{i18n
                (concat
                  "admin.config.mcp.clients.preset_help."
                  this.selectedClientPresetId
                )
              }}</p>
            <Form
              @data={{this.newClientFormData}}
              @isLoading={{this.saving}}
              @onSubmit={{this.createClient}}
              as |form|
            >
              <form.Field
                @description={{i18n
                  "admin.config.mcp.clients.name_description"
                }}
                @format="large"
                @name="name"
                @title={{i18n "admin.config.mcp.clients.name"}}
                @type="input"
                @validation="required"
                as |field|
              ><field.Control /></form.Field>
              <form.Field
                @description={{i18n
                  "admin.config.mcp.clients.client_id_description"
                }}
                @format="large"
                @name="client_id"
                @title={{i18n "admin.config.mcp.clients.client_id"}}
                @type="input"
                @validation="required"
                as |field|
              ><field.Control /></form.Field>
              <form.Field
                @description={{i18n
                  "admin.config.mcp.clients.redirect_uris_description"
                }}
                @format="full"
                @name="redirect_uris"
                @title={{i18n "admin.config.mcp.clients.redirect_uris"}}
                @type="textarea"
                @validation="required"
                as |field|
              ><field.Control @height={{100}} /></form.Field>
              <form.Submit @label="admin.config.mcp.clients.create" />
            </Form>
          </:content>
        </AdminConfigAreaCard>
      {{else}}
        <BackButton
          @label="admin.config.mcp.clients.back"
          @models={{this.clientsRoute.models}}
          @route={{this.clientsRoute.route}}
        />
        <section class="admin-mcp__client-presets">
          <h2>{{i18n "admin.config.mcp.clients.preset_title"}}</h2>
          <p>{{i18n "admin.config.mcp.clients.preset_description"}}</p>
          <AdminSectionLandingWrapper>
            {{#each this.clientPresetIds as |preset|}}
              <AdminSectionLandingItem
                data-client-preset-id={{preset}}
                @descriptionLabel={{concat
                  "admin.config.mcp.clients.preset_descriptions."
                  preset
                }}
                @titleLabel={{concat
                  "admin.config.mcp.clients.presets."
                  preset
                }}
              >
                <:buttons as |buttons|>
                  <buttons.Default
                    @action={{fn this.selectClientPreset preset}}
                    @icon="gear"
                    @label="admin.config.mcp.clients.use_preset"
                  />
                </:buttons>
              </AdminSectionLandingItem>
            {{/each}}
          </AdminSectionLandingWrapper>
        </section>
      {{/if}}
    {{else if (eq @section "client-edit")}}
      <BackButton @model={{this.client.id}} @route={{this.clientRoute}} />
      <AdminConfigAreaCard @heading="admin.config.mcp.clients.edit">
        <:content>
          <p>{{i18n this.clientManagementDescription}}</p>
          <Form
            class="admin-mcp__edit-client-form"
            @commitOnSubmit={{false}}
            @data={{this.clientEditData}}
            @isLoading={{this.saving}}
            @onRegisterApi={{this.registerClientForm}}
            @onSubmit={{this.updateClient}}
            as |form|
          >
            <form.Field
              @description={{i18n "admin.config.mcp.clients.name_description"}}
              @format="large"
              @name="name"
              @title={{i18n "admin.config.mcp.clients.name"}}
              @type="input"
              @validation="required"
              as |field|
            ><field.Control /></form.Field>
            <form.Field
              @description={{i18n
                "admin.config.mcp.clients.redirect_uris_description"
              }}
              @format="full"
              @name="redirect_uris"
              @title={{i18n "admin.config.mcp.clients.redirect_uris"}}
              @type="textarea"
              @validation="required"
              as |field|
            ><field.Control @height={{100}} /></form.Field>
            <form.Submit @label="save" />
            <DButton
              class="btn-default admin-mcp__cancel-client-edit"
              @action={{this.cancelClientEdit}}
              @disabled={{this.saving}}
              @label="cancel"
            />
          </Form>
        </:content>
      </AdminConfigAreaCard>
    {{else if (eq @section "client-detail")}}
      <BackButton
        @label="admin.config.mcp.clients.back"
        @models={{this.clientsRoute.models}}
        @route={{this.clientsRoute.route}}
      />
      <DPageSubheader
        @descriptionLabel={{i18n "admin.config.mcp.clients.detail_description"}}
        @titleLabel={{this.client.name}}
      >
        <:actions as |actions|>
          <actions.Default
            class="admin-mcp__edit-client"
            @label="admin.config.mcp.clients.edit"
            @route={{this.clientEditRoute}}
            @routeModels={{array this.client.id}}
          />
          <actions.Default
            @action={{fn this.toggleClientBlock this.client}}
            @label={{if
              this.client.blocked
              "admin.config.mcp.actions.unblock_client"
              "admin.config.mcp.actions.block_client"
            }}
          />
          {{#if (eq this.client.registration_type "cimd")}}
            <actions.Default
              @action={{fn this.refreshClient this.client}}
              @label="admin.config.mcp.actions.refresh_metadata"
            />
          {{/if}}
        </:actions>
      </DPageSubheader>
      <AdminConfigAreaCard @heading="admin.config.mcp.clients.detail_title">
        <:content>
          <dl class="admin-mcp__detail-list">
            <div><dt>{{i18n "admin.config.mcp.clients.client_id"}}</dt><dd><code
                >{{this.client.client_id}}</code></dd></div>
            <div><dt>{{i18n "admin.config.mcp.clients.trust"}}</dt><dd><span
                  class="admin-mcp__status"
                  data-state={{this.client.trust_state}}
                >{{mcpValue
                    "client_trust"
                    this.client.trust_state
                  }}</span></dd></div>
            {{#if this.client.domain}}
              <div><dt>{{i18n "admin.config.mcp.clients.domain"}}</dt><dd
                >{{this.client.domain}}</dd></div>
            {{/if}}
            <div><dt>{{i18n
                  "admin.config.mcp.clients.registration_type"
                }}</dt><dd>{{mcpValue
                  "registration_type"
                  this.client.registration_type
                }}</dd></div>
            <div><dt>{{i18n "admin.config.mcp.clients.redirect_uris"}}</dt><dd>
                <ul class="admin-mcp__uri-list">
                  {{#each this.client.redirect_uris as |uri|}}
                    <li><code>{{uri}}</code></li>
                  {{/each}}
                </ul>
              </dd></div>
            <div><dt>{{i18n "admin.config.mcp.clients.management"}}</dt><dd
              >{{i18n this.clientManagementLabel}}</dd></div>
            <div><dt>{{i18n "admin.config.mcp.clients.first_seen"}}</dt><dd
              >{{dFormatDate this.client.first_seen_at}}</dd></div>
            <div><dt>{{i18n "admin.config.mcp.clients.last_seen"}}</dt><dd>{{#if
                  this.client.last_seen_at
                }}{{dFormatDate this.client.last_seen_at}}{{else}}{{i18n
                    "admin.config.mcp.never"
                  }}{{/if}}</dd></div>
          </dl>
        </:content>
      </AdminConfigAreaCard>
    {{else if (eq @section "authorizations")}}
      <DPageSubheader
        @descriptionLabel={{i18n "admin.config.mcp.authorizations.description"}}
        @titleLabel={{i18n "admin.config.mcp.authorizations.title"}}
      />
      {{#if this.siteSettings.admin_new_navigation}}
        <DFilterControls
          @inputPlaceholder={{i18n
            "admin.config.mcp.authorizations.search_placeholder"
          }}
          @onResetFilters={{fn this.updateFilter "authorizationFilter" ""}}
          @onTextFilterChange={{fn this.updateTextFilter "authorizationFilter"}}
          @showNoResults={{false}}
        />
      {{else}}
        <Form
          class="admin-mcp__table-filter"
          @data={{this.authorizationFilterFormData}}
          @onSet={{this.updateFilter}}
          as |form|
        >
          <form.Field
            @name="authorizationFilter"
            @showOptional={{false}}
            @showTitle={{false}}
            @title={{i18n "admin.config.mcp.authorizations.search_placeholder"}}
            @type="input"
            as |field|
          >
            <field.Control
              placeholder={{i18n
                "admin.config.mcp.authorizations.search_placeholder"
              }}
            />
          </form.Field>
        </Form>
      {{/if}}
      <DLoadMore
        class="admin-mcp__load-more"
        @action={{this.loadMoreAuthorizations}}
        @enabled={{this.canLoadMoreAuthorizations}}
        @isLoading={{this.authorizationLoading}}
        @rootMargin="0px 0px 250px 0px"
      >
        <table class="d-table admin-mcp__table admin-mcp__authorizations-table">
          <colgroup>
            <col class="admin-mcp__authorizations-client-column" />
            <col class="admin-mcp__authorizations-user-column" />
            <col class="admin-mcp__authorizations-scopes-column" />
            <col class="admin-mcp__authorizations-last-used-column" />
            <col class="admin-mcp__authorizations-status-column" />
            <col class="admin-mcp__authorizations-actions-column" />
          </colgroup>
          <thead class="d-table__header"><tr class="d-table__row"><th
                class="d-table__cell --overview"
              >{{i18n "admin.config.mcp.authorizations.client"}}</th><th
                class="d-table__cell --detail"
              >{{i18n "admin.config.mcp.authorizations.user"}}</th><th
                class="d-table__cell --detail"
              >{{i18n "admin.config.mcp.authorizations.scopes"}}</th><th
                class="d-table__cell --detail"
              >{{i18n "admin.config.mcp.authorizations.last_used"}}</th><th
                class="d-table__cell --detail"
              >{{i18n "admin.config.mcp.authorizations.status"}}</th><th
                class="d-table__cell --controls"
              ><span class="sr-only">{{i18n
                    "admin.config.mcp.authorizations.actions"
                  }}</span></th></tr></thead>
          <tbody class="d-table__body">
            {{#each this.filteredAuthorizations as |authorization|}}
              <tr class="d-table__row">
                <td class="d-table__cell --overview"><span
                    class="d-table__overview-name"
                  >{{authorization.client_name}}</span></td>
                <td class="d-table__cell --detail"><div
                    class="d-table__mobile-label"
                  >{{i18n
                      "admin.config.mcp.authorizations.user"
                    }}</div>{{authorization.username}}</td>
                <td class="d-table__cell --detail"><div
                    class="d-table__mobile-label"
                  >{{i18n "admin.config.mcp.authorizations.scopes"}}</div><code
                  >{{listValue authorization.scopes}}</code></td>
                <td class="d-table__cell --detail"><div
                    class="d-table__mobile-label"
                  >{{i18n
                      "admin.config.mcp.authorizations.last_used"
                    }}</div>{{#if authorization.last_used_at}}{{dAgeWithTooltip
                      authorization.last_used_at
                      format="medium"
                    }}{{else}}{{i18n "admin.config.mcp.never"}}{{/if}}</td>
                <td class="d-table__cell --detail"><div
                    class="d-table__mobile-label"
                  >{{i18n "admin.config.mcp.authorizations.status"}}</div><span
                    class="admin-mcp__status"
                    data-state={{authorization.status}}
                  >{{mcpValue
                      "authorization_status"
                      authorization.status
                    }}</span></td>
                <td class="d-table__cell --controls">{{#if
                    (neq authorization.status "revoked")
                  }}<DButton
                      class="btn-small btn-danger"
                      @action={{fn this.revokeAuthorization authorization}}
                      @label="admin.config.mcp.actions.revoke"
                    />{{/if}}</td>
              </tr>
            {{else}}
              <tr class="d-table__row"><td
                  class="d-table__cell"
                  colspan="6"
                >{{this.authorizationsEmptyText}}</td></tr>
            {{/each}}
          </tbody>
        </table>
      </DLoadMore>
      <DConditionalLoadingSpinner @condition={{this.authorizationLoading}} />
    {{else if (eq @section "activity")}}
      {{#if this.siteSettings.admin_new_navigation}}
        <DPageSubheader
          @descriptionLabel={{i18n "admin.config.mcp.activity.description"}}
          @mobile="buttons"
          @titleLabel={{i18n "admin.config.mcp.activity.title"}}
        >
          <:actions as |actions|>
            <actions.Wrapped>
              <DashboardDateRange
                @compact={{true}}
                @endDate={{this.activityEndDate}}
                @period={{this.activityPeriod}}
                @setCustomDateRange={{this.setActivityCustomDateRange}}
                @setPeriod={{this.setActivityPeriod}}
                @startDate={{this.activityStartDate}}
              />
            </actions.Wrapped>
          </:actions>
        </DPageSubheader>
        <DFilterControls
          @dropdownOptions={{this.activityOutcomeDropdownOptions}}
          @dropdownValue={{this.activityOutcome}}
          @inputPlaceholder={{i18n
            "admin.config.mcp.activity.search_placeholder"
          }}
          @onDropdownFilterChange={{fn this.updateFilter "activityOutcome"}}
          @onResetFilters={{this.resetActivityFilters}}
          @onTextFilterChange={{fn this.updateTextFilter "activityFilter"}}
          @showNoResults={{false}}
        />
      {{else}}
        <DPageSubheader
          @descriptionLabel={{i18n "admin.config.mcp.activity.description"}}
          @titleLabel={{i18n "admin.config.mcp.activity.title"}}
        />
        <Form
          class="admin-mcp__activity-filters"
          @data={{this.activityFilterFormData}}
          @onSet={{this.updateFilter}}
          as |form|
        >
          <form.Field
            class="admin-mcp__filter-search"
            @format="full"
            @name="activityFilter"
            @showOptional={{false}}
            @showTitle={{false}}
            @title={{i18n "admin.config.mcp.activity.search_placeholder"}}
            @type="input"
            as |field|
          >
            <field.Control
              placeholder={{i18n
                "admin.config.mcp.activity.search_placeholder"
              }}
            />
          </form.Field>
          <DashboardDateRange
            @endDate={{this.activityEndDate}}
            @period={{this.activityPeriod}}
            @setCustomDateRange={{this.setActivityCustomDateRange}}
            @setPeriod={{this.setActivityPeriod}}
            @startDate={{this.activityStartDate}}
          />
          <form.Field
            class="admin-mcp__activity-outcome"
            @name="activityOutcome"
            @showOptional={{false}}
            @showTitle={{false}}
            @title={{i18n "admin.config.mcp.activity.outcome"}}
            @type="select"
            as |field|
          >
            <field.Control
              aria-label={{i18n "admin.config.mcp.activity.outcome"}}
              @includeNone={{false}}
              @options={{this.activityOutcomeOptions}}
              @variant="static"
            />
          </form.Field>
        </Form>
      {{/if}}
      {{#if this.hasActivity}}
        <div class="admin-mcp__activity-metrics">
          <dl class="admin-mcp__metric-grid">
            <div><dt>{{i18n "admin.config.mcp.activity.tool_calls"}}</dt><dd
              >{{this.metrics.tool_calls}}</dd></div><div><dt>{{i18n
                  "admin.config.mcp.activity.failed_tool_calls"
                }}</dt><dd
                class="admin-mcp__activity-failed-tool-calls"
              >{{this.metrics.failed_tool_calls}}</dd></div><div><dt>{{i18n
                  "admin.config.mcp.activity.rate_limits"
                }}</dt><dd>{{this.metrics.rate_limits}}</dd></div><div><dt
              >{{i18n "admin.config.mcp.activity.p95_latency"}}</dt><dd
                class="admin-mcp__activity-p95-latency"
              >{{#if this.hasP95Latency}}{{i18n
                    "admin.config.mcp.activity.duration_value"
                    milliseconds=this.metrics.p95_latency_ms
                  }}{{else}}{{i18n
                    "admin.config.mcp.activity.no_latency"
                  }}{{/if}}</dd></div>
          </dl>
        </div>
      {{/if}}
      <DLoadMore
        class="admin-mcp__load-more"
        @action={{this.loadMoreActivity}}
        @enabled={{this.canLoadMoreActivity}}
        @isLoading={{this.activityLoading}}
        @rootMargin="0px 0px 250px 0px"
      >
        <table class="d-table admin-mcp__table admin-mcp__activity-table">
          <thead class="d-table__header"><tr class="d-table__row"><th
                class="d-table__cell --detail"
              >{{i18n "admin.config.mcp.activity.time"}}</th><th
                class="d-table__cell --overview"
              >{{i18n "admin.config.mcp.activity.method"}}</th><th
                class="d-table__cell --detail"
              >{{i18n "admin.config.mcp.activity.user"}}</th><th
                class="d-table__cell --detail"
              >{{i18n "admin.config.mcp.activity.outcome"}}</th><th
                class="d-table__cell --detail"
              >{{i18n "admin.config.mcp.activity.duration"}}</th><th
                class="d-table__cell --detail"
              >{{i18n "admin.config.mcp.activity.request_id"}}</th></tr></thead>
          <tbody class="d-table__body">{{#each this.activity as |event|}}<tr
                class="d-table__row"
              ><td class="d-table__cell --detail"><div
                    class="d-table__mobile-label"
                  >{{i18n "admin.config.mcp.activity.time"}}</div>{{dFormatDate
                    event.created_at
                  }}</td><td class="d-table__cell --overview"><span
                    class="d-table__overview-name"
                  >{{event.tool}}</span><small>{{event.method}}</small></td><td
                  class="d-table__cell --detail"
                ><div class="d-table__mobile-label">{{i18n
                      "admin.config.mcp.activity.user"
                    }}</div>{{event.username}}</td><td
                  class="d-table__cell --detail"
                ><div class="d-table__mobile-label">{{i18n
                      "admin.config.mcp.activity.outcome"
                    }}</div><span
                    class="admin-mcp__status"
                    data-state={{event.outcome}}
                  >{{mcpValue "activity_outcome" event.outcome}}</span></td><td
                  class="d-table__cell --detail"
                ><div class="d-table__mobile-label">{{i18n
                      "admin.config.mcp.activity.duration"
                    }}</div>{{event.duration_ms}}
                  ms</td><td class="d-table__cell --detail"><div
                    class="d-table__mobile-label"
                  >{{i18n "admin.config.mcp.activity.request_id"}}</div><code
                  >{{event.request_id}}</code></td></tr>{{else}}<tr
                class="d-table__row"
              ><td
                  class="d-table__cell"
                  colspan="6"
                >{{this.activityEmptyText}}</td></tr>{{/each}}</tbody>
        </table>
      </DLoadMore>
      <DConditionalLoadingSpinner @condition={{this.activityLoading}} />
    {{/if}}
  </template>
}
