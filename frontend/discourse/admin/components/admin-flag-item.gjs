/* eslint-disable ember/no-tracked-properties-from-args */
import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { LinkTo } from "@ember/routing";
import { service } from "@ember/service";
import { trustHTML } from "@ember/template";
import {
  adminPageRoute,
  transitionToAdminPage,
} from "discourse/admin/lib/admin-detail-routes";
import { SYSTEM_FLAG_IDS } from "discourse/admin/lib/constants";
import DMenu from "discourse/float-kit/components/d-menu";
import { ajax } from "discourse/lib/ajax";
import { popupAjaxError } from "discourse/lib/ajax-error";
import DButton from "discourse/ui-kit/d-button";
import DDropdownMenu from "discourse/ui-kit/d-dropdown-menu";
import DToggleSwitch from "discourse/ui-kit/d-toggle-switch";
import dConcatClass from "discourse/ui-kit/helpers/d-concat-class";
import { i18n } from "discourse-i18n";

// TODO (ui-kit-reorderable-list-cleanup) delete this file once
// `enable_new_reordering_controls` ships; `admin-flag-item-reorderable.gjs` replaces it.
export default class AdminFlagItem extends Component {
  @service dialog;
  @service router;
  @service siteSettings;

  @tracked enabled = this.args.flag.enabled;

  @tracked isSaved = true;

  get editRoute() {
    return adminPageRoute("adminConfig.flags.edit", [], this.siteSettings)
      .route;
  }

  get canMove() {
    return this.args.flag.id !== SYSTEM_FLAG_IDS.notify_user;
  }

  get canEdit() {
    return !this.args.flag.system;
  }

  get canDelete() {
    return this.canEdit && !this.args.flag.is_used;
  }

  get editTitle() {
    return this.canEdit
      ? "admin.config_areas.flags.form.edit_flag"
      : "admin.config_areas.flags.form.non_editable";
  }

  get deleteTitle() {
    return this.canDelete
      ? "admin.config_areas.flags.form.delete_flag"
      : "admin.config_areas.flags.form.non_deletable";
  }

  @action
  toggleFlagEnabled(flag) {
    this.enabled = !this.enabled;
    this.isSaved = false;

    return ajax(`/admin/config/flags/${flag.id}/toggle`, {
      type: "PUT",
    })
      .then(() => {
        this.args.flag.enabled = this.enabled;
      })
      .catch((error) => {
        this.enabled = !this.enabled;
        return popupAjaxError(error);
      })
      .finally(() => {
        this.isSaved = true;
      });
  }

  @action
  onRegisterApi(api) {
    this.dMenu = api;
  }

  @action
  moveUp() {
    this.isSaved = false;
    this.args.moveFlagCallback(this.args.flag, "up").finally(() => {
      this.isSaved = true;
      this.dMenu.close();
    });
  }

  @action
  moveDown() {
    this.isSaved = false;
    this.args.moveFlagCallback(this.args.flag, "down").finally(() => {
      this.isSaved = true;
      this.dMenu.close();
    });
  }

  @action
  edit() {
    transitionToAdminPage(
      this.router,
      this.siteSettings,
      "adminConfig.flags.edit",
      this.args.flag
    );
  }

  @action
  delete() {
    this.isSaved = false;
    this.dialog.yesNoConfirm({
      message: i18n("admin.config_areas.flags.delete_confirm", {
        name: this.args.flag.name,
      }),
      didConfirm: async () => {
        try {
          await this.args.deleteFlagCallback(this.args.flag);
          this.isSaved = true;
          this.dMenu.close();
        } catch (error) {
          popupAjaxError(error);
        }
      },
      didCancel: () => {
        this.isSaved = true;
        this.dMenu.close();
      },
    });
  }

  <template>
    <tr
      class={{dConcatClass
        "d-table__row admin-flag-item"
        @flag.name_key
        (if this.isSaved "saved")
      }}
    >
      <td class="d-table__cell --overview">
        {{#if this.canEdit}}
          <LinkTo
            class="d-table__overview-link"
            @model={{@flag}}
            @route={{this.editRoute}}
          >
            <div
              class="d-table__overview-name admin-flag-item__name"
            >{{@flag.name}}</div>
            <div class="d-table__overview-about">{{trustHTML
                @flag.description
              }}</div>
          </LinkTo>
        {{else}}
          <div
            class="d-table__overview-name admin-flag-item__name"
          >{{@flag.name}}</div>
          <div class="d-table__overview-about">{{trustHTML
              @flag.description
            }}</div>
        {{/if}}
      </td>
      <td class="d-table__cell --detail">
        <div class="d-table__mobile-label">
          {{i18n "admin.config_areas.flags.enabled"}}
        </div>
        <DToggleSwitch
          class="admin-flag-item__toggle {{@flag.name_key}}"
          @state={{this.enabled}}
          {{on "click" (fn this.toggleFlagEnabled @flag)}}
        />
      </td>
      <td class="d-table__cell --controls">
        <div class="d-table__cell-actions">

          <DButton
            class="btn-default btn-small admin-flag-item__edit"
            @action={{this.edit}}
            @disabled={{not this.canEdit}}
            @label="admin.config_areas.flags.edit"
            @title={{this.editTitle}}
          />

          {{#if this.canMove}}
            <DMenu
              @icon="ellipsis-vertical"
              @identifier="flag-menu"
              @onRegisterApi={{this.onRegisterApi}}
              @title={{i18n "admin.config_areas.flags.more_options.title"}}
              @triggerClass="btn-default"
            >
              <:content>
                <DDropdownMenu as |dropdown|>
                  {{#unless @isFirstFlag}}
                    <dropdown.item>
                      <DButton
                        class="btn-transparent admin-flag-item__move-up"
                        @action={{this.moveUp}}
                        @icon="arrow-up"
                        @label="admin.config_areas.flags.more_options.move_up"
                      />
                    </dropdown.item>
                  {{/unless}}
                  {{#unless @isLastFlag}}
                    <dropdown.item>
                      <DButton
                        class="btn-transparent admin-flag-item__move-down"
                        @action={{this.moveDown}}
                        @icon="arrow-down"
                        @label="admin.config_areas.flags.more_options.move_down"
                      />
                    </dropdown.item>
                  {{/unless}}

                  <dropdown.item>
                    <DButton
                      class="btn-transparent --danger admin-flag-item__delete"
                      @action={{this.delete}}
                      @disabled={{not this.canDelete}}
                      @icon="trash-can"
                      @label="admin.config_areas.flags.delete"
                      @title={{this.deleteTitle}}
                    />
                  </dropdown.item>
                </DDropdownMenu>
              </:content>
            </DMenu>
          {{/if}}
        </div>
      </td>
    </tr>
  </template>
}
