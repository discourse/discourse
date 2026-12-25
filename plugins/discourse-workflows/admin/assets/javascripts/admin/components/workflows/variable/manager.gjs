import { concat } from "@ember/helper";
import { action } from "@ember/object";
import { service } from "@ember/service";
import DMenu from "discourse/float-kit/components/d-menu";
import { ajax } from "discourse/lib/ajax";
import { popupAjaxError } from "discourse/lib/ajax-error";
import { clipboardCopy } from "discourse/lib/utilities";
import DButton from "discourse/ui-kit/d-button";
import DDropdownMenu from "discourse/ui-kit/d-dropdown-menu";
import DPageHeaderActions from "discourse/ui-kit/d-page-header-actions";
import DUserLink from "discourse/ui-kit/d-user-link";
import dAvatar from "discourse/ui-kit/helpers/d-avatar";
import { i18n } from "discourse-i18n";
import AdminTable from "../admin-table.gjs";
import EmptyState from "../empty-state.gjs";
import PaginatedListManager from "../paginated-list-manager.js";
import VariableModal from "./modal.gjs";

export default class VariablesManager extends PaginatedListManager {
  @service toasts;
  @service workflowsNodeTypes;

  get collectionKey() {
    return "variables";
  }

  get basePath() {
    return "/admin/plugins/discourse-workflows/variables";
  }

  @action
  addVariable() {
    this.modal.show(VariableModal, {
      model: {
        variable: null,
        onSave: async (data) => {
          await ajax(this.apiUrl, {
            type: "POST",
            data,
          });
          this.workflowsNodeTypes.invalidateWorkflowVars();
          await this.loadItems();
        },
      },
    });
  }

  @action
  editVariable(variable) {
    this.modal.show(VariableModal, {
      model: {
        variable,
        onSave: async (data) => {
          await ajax(`${this.basePath}/${variable.id}.json`, {
            type: "PUT",
            data,
          });
          this.workflowsNodeTypes.invalidateWorkflowVars();
          await this.loadItems();
        },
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
          await ajax(`${this.basePath}/${variable.id}.json`, {
            type: "DELETE",
          });
          this.workflowsNodeTypes.invalidateWorkflowVars();
          await this.loadItems();
        } catch (e) {
          popupAjaxError(e);
        }
      },
    });
  }

  @action
  async copySyntax(key) {
    await clipboardCopy(`$vars.${key}`);
    this.toasts.success({
      duration: "short",
      data: { message: i18n("discourse_workflows.variables.copied") },
    });
  }

  <template>
    <AdminTable
      @canLoadMore={{this.canLoadMore}}
      @isLoading={{this.isLoading}}
      @items={{this.items}}
      @loadingMore={{this.loadingMore}}
      @loadMore={{this.loadMore}}
    >
      <:empty>
        <EmptyState
          @buttonLabel="discourse_workflows.variables.add_first"
          @description={{i18n
            "discourse_workflows.variables.empty_description"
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
        <DPageHeaderActions>
          <:default as |actions|>
            <actions.Primary
              @action={{this.addVariable}}
              @icon="plus"
              @label="discourse_workflows.variables.add"
            />
          </:default>
          <:inPlace>
            <DButton
              class="btn-primary btn-small"
              @action={{this.addVariable}}
              @icon="plus"
              @label="discourse_workflows.variables.add"
            />
          </:inPlace>
        </DPageHeaderActions>
      </:toolbar>
      <:head>
        <th class="d-table__header-cell">{{i18n
            "discourse_workflows.variables.key"
          }}</th>
        <th class="d-table__header-cell">{{i18n
            "discourse_workflows.variables.value"
          }}</th>
        <th class="d-table__header-cell">{{i18n
            "discourse_workflows.variables.creator"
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
          {{variable.value}}
        </td>
        <td class="d-table__cell --detail">
          <div class="d-table__mobile-label">
            {{i18n "discourse_workflows.variables.creator"}}
          </div>
          <DUserLink
            class="workflows-variables__creator"
            @user={{variable.created_by}}
          >
            {{dAvatar variable.created_by imageSize="tiny"}}
            <span>{{variable.created_by.username}}</span>
          </DUserLink>
        </td>
        <td class="d-table__cell --detail">
          <div class="d-table__mobile-label">
            {{i18n "discourse_workflows.variables.usage_syntax"}}
          </div>
          <DButton
            class="btn-flat btn-small workflows-variables__syntax"
            @action={{fn this.copySyntax variable.key}}
            @icon="copy"
            @title="discourse_workflows.variables.copy_syntax"
            @translatedLabel={{concat "$vars." variable.key}}
          />
        </td>
        <td class="d-table__cell --controls">
          <div class="d-table__cell-actions">
            <DButton
              class="btn-default btn-small"
              @action={{fn this.editVariable variable}}
              @label="discourse_workflows.edit"
              @title="discourse_workflows.variables.edit"
            />
            <DMenu
              @icon="ellipsis-vertical"
              @identifier="workflows-variable-menu"
              @title={{i18n "discourse_workflows.more_options"}}
              @triggerClass="btn-default"
            >
              <:content>
                <DDropdownMenu as |dropdown|>
                  <dropdown.item>
                    <DButton
                      class="btn-danger"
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
