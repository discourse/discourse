import Component from "@glimmer/component";
import { concat } from "@ember/helper";
import { action } from "@ember/object";
import { service } from "@ember/service";
import DMenu from "discourse/float-kit/components/d-menu";
import { ajax } from "discourse/lib/ajax";
import { popupAjaxError } from "discourse/lib/ajax-error";
import { clipboardCopy } from "discourse/lib/utilities";
import Category from "discourse/models/category";
import DButton from "discourse/ui-kit/d-button";
import DDropdownMenu from "discourse/ui-kit/d-dropdown-menu";
import { i18n } from "discourse-i18n";
import { workflowVariableTypeLabel } from "../../lib/workflows/variable-types.js";
import AdminTable from "./admin-table.gjs";
import EmptyState from "./empty-state.gjs";
import VariablesPublishNotice from "./variables-publish-notice.gjs";
import WorkflowVariableModal from "./workflow-variable-modal.gjs";

export default class WorkflowVariables extends Component {
  @service currentUser;
  @service dialog;
  @service modal;
  @service site;
  @service toasts;

  get workflow() {
    return this.args.workflow;
  }

  get variables() {
    return this.workflow.variables;
  }

  get basePath() {
    return `/admin/plugins/discourse-workflows/workflows/${this.workflow.id}/variables`;
  }

  get #isPublished() {
    return (
      Boolean(this.workflow.activeVersionId) &&
      !this.workflow.hasUnpublishedChanges
    );
  }

  @action
  addVariable() {
    this.modal.show(WorkflowVariableModal, {
      model: {
        variable: null,
        variables: this.variables,
        onSave: (data) => this.createVariable(data),
      },
    });
  }

  @action
  editVariable(variable) {
    this.modal.show(WorkflowVariableModal, {
      model: {
        variable,
        variables: this.variables,
        onSave: (data) => this.updateVariable(variable, data),
      },
    });
  }

  @action
  deleteVariable(variable) {
    this.dialog.deleteConfirm({
      message: i18n("discourse_workflows.variables.delete_confirm", {
        key: variable.key,
      }),
      didConfirm: async () => {
        try {
          const response = await ajax(`${this.basePath}/${variable.id}.json`, {
            type: "DELETE",
          });
          this.workflow.variables = this.variables.filter(
            (v) => v.id !== variable.id
          );
          this.#applyWorkflowState(response.workflow);
        } catch (e) {
          popupAjaxError(e);
        }
      },
    });
  }

  @action
  async copySyntax(key) {
    await clipboardCopy(`$workflow_vars.${key}`);
    this.toasts.success({
      duration: "short",
      data: { message: i18n("discourse_workflows.variables.copied") },
    });
  }

  @action
  displayValue(variable) {
    const value = variable.value ?? "";
    if (value === "") {
      return "";
    }

    const parts = value.split("|");

    switch (variable.variable_type) {
      case "boolean":
        return i18n(value === "true" ? "yes_value" : "no_value");
      case "category":
      case "category_list":
        return parts
          .map((id) => Category.findById(parseInt(id, 10))?.name ?? id)
          .join(", ");
      case "group":
      case "group_list":
        return parts
          .map(
            (id) =>
              this.site.groups?.find((group) => `${group.id}` === id)?.name ??
              id
          )
          .join(", ");
      case "tag_list":
      case "simple_list":
        return parts.join(", ");
      default:
        return value;
    }
  }

  async createVariable({ value, ...definition }) {
    const wasPublished = this.#isPublished;
    const result = await ajax(`${this.basePath}.json`, {
      type: "POST",
      data: definition,
    });
    this.#applyResult(result);

    if (!this.#sameValue(definition.variable_type, "", value)) {
      await this.#saveValue(result.variable, value);
    }

    this.#toastIfPublished(wasPublished);
  }

  async updateVariable(variable, { value, ...definition }) {
    const wasPublished = this.#isPublished;
    const typeChanged =
      variable.variable_type !== definition.variable_type ||
      JSON.stringify(variable.type_options ?? {}) !==
        JSON.stringify(definition.type_options);

    // The backend refuses a type change while a value of the old type is set.
    if (typeChanged && (variable.value ?? "") !== "") {
      variable = await this.#saveValue(variable, "");
    }

    if (
      typeChanged ||
      variable.key !== definition.key ||
      (variable.description ?? "") !== definition.description
    ) {
      const result = await ajax(`${this.basePath}/${variable.id}.json`, {
        type: "PUT",
        data: definition,
      });
      variable = this.#applyResult(result);
    }

    if (!this.#sameValue(definition.variable_type, variable.value, value)) {
      await this.#saveValue(variable, value);
    }

    this.#toastIfPublished(wasPublished);
  }

  #sameValue(variableType, saved, value) {
    // An unset boolean shows as "off", so saving "false" would change nothing.
    const normalizedSaved =
      variableType === "boolean" ? saved || "false" : (saved ?? "");
    return normalizedSaved === value;
  }

  async #saveValue(variable, value) {
    const result = await ajax(`${this.basePath}/${variable.id}/value.json`, {
      type: "PUT",
      data: { value },
    });
    return this.#applyResult(result);
  }

  #applyResult({ variable, workflow }) {
    const exists = this.variables.some((v) => v.id === variable.id);
    this.workflow.variables = exists
      ? this.variables.map((v) => (v.id === variable.id ? variable : v))
      : [...this.variables, variable];
    this.#applyWorkflowState(workflow);
    return variable;
  }

  #applyWorkflowState(workflow) {
    this.workflow.setProperties({
      versionId: workflow.version_id,
      activeVersionId: workflow.active_version_id,
      hasUnpublishedChanges: workflow.has_unpublished_changes,
    });
  }

  #toastIfPublished(wasPublished) {
    if (wasPublished && this.#isPublished) {
      this.toasts.success({
        duration: "short",
        data: {
          message: i18n(
            "discourse_workflows.workflow_variables.value_published"
          ),
        },
      });
    }
  }

  <template>
    {{#if this.variables.length}}
      <VariablesPublishNotice @workflow={{this.workflow}} />
    {{/if}}

    <AdminTable
      @canLoadMore={{false}}
      @items={{this.variables}}
      @rowClass="workflows-variables__row"
    >
      <:empty>
        <EmptyState
          @buttonLabel="discourse_workflows.variables.add_first"
          @description={{i18n
            "discourse_workflows.workflow_variables.empty_description"
          }}
          @emoji="wave"
          @onAction={{this.addVariable}}
          @title={{i18n
            "discourse_workflows.variables.empty_title"
            username=this.currentUser.displayName
          }}
        />
      </:empty>
      <:toolbar>
        <DButton
          class="btn-primary btn-small"
          @action={{this.addVariable}}
          @icon="plus"
          @label="discourse_workflows.variables.add"
        />
      </:toolbar>
      <:head>
        <th class="d-table__header-cell">{{i18n
            "discourse_workflows.variables.key"
          }}</th>
        <th class="d-table__header-cell">{{i18n
            "discourse_workflows.variables.value"
          }}</th>
        <th class="d-table__header-cell">{{i18n
            "discourse_workflows.workflow_variables.type"
          }}</th>
        <th class="d-table__header-cell">{{i18n
            "discourse_workflows.variables.usage_syntax"
          }}</th>
        <th class="d-table__header-cell"></th>
      </:head>
      <:row as |variable|>
        <td class="d-table__cell --overview">
          <strong class="d-table__overview-name">{{variable.key}}</strong>
        </td>
        <td class="d-table__cell --detail">
          <div class="d-table__mobile-label">
            {{i18n "discourse_workflows.variables.value"}}
          </div>
          {{this.displayValue variable}}
        </td>
        <td class="d-table__cell --detail">
          <div class="d-table__mobile-label">
            {{i18n "discourse_workflows.workflow_variables.type"}}
          </div>
          {{workflowVariableTypeLabel variable.variable_type}}
        </td>
        <td class="d-table__cell --detail">
          <div class="d-table__mobile-label">
            {{i18n "discourse_workflows.variables.usage_syntax"}}
          </div>
          <DButton
            class="btn-flat btn-small"
            @action={{fn this.copySyntax variable.key}}
            @icon="copy"
            @title="discourse_workflows.variables.copy_syntax"
            @translatedLabel={{concat "$workflow_vars." variable.key}}
          />
        </td>
        <td class="d-table__cell --controls">
          <div class="d-table__cell-actions">
            <DButton
              class="btn-default btn-small workflows-variables__edit"
              @action={{fn this.editVariable variable}}
              @label="discourse_workflows.edit"
              @title="discourse_workflows.workflow_variables.edit_variable"
            />
            <DMenu
              @icon="ellipsis-vertical"
              @identifier="workflows-workflow-variable-menu"
              @title={{i18n "discourse_workflows.more_options"}}
              @triggerClass="btn-default workflows-variables__menu-trigger"
            >
              <:content>
                <DDropdownMenu as |dropdown|>
                  <dropdown.item>
                    <DButton
                      class="btn-danger workflows-variables__delete"
                      @action={{fn this.deleteVariable variable}}
                      @icon="trash-can"
                      @label="discourse_workflows.delete"
                    />
                  </dropdown.item>
                </DDropdownMenu>
              </:content>
            </DMenu>
          </div>
        </td>
      </:row>
    </AdminTable>
  </template>
}
