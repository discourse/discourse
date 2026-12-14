import Component from "@glimmer/component";
import { action } from "@ember/object";
import { service } from "discourse/lib/service";
import AdminFlagItem from "discourse/admin/components/admin-flag-item";
import { ajax } from "discourse/lib/ajax";
import { popupAjaxError } from "discourse/lib/ajax-error";
import { removeValueFromArray } from "discourse/lib/array-tools";
import { bind } from "discourse/lib/decorators";
import { autoTrackedArray } from "discourse/lib/tracked-tools";
import { i18n } from "discourse-i18n";
import SiteService from "discourse/services/site";

// TODO (ui-kit-reorderable-list-cleanup) delete this file once
// `enable_new_reordering_controls` ships; `flags-reorderable.gjs` replaces it.
export default class AdminConfigAreasFlags extends Component {
  @service(() => SiteService) site;

  @autoTrackedArray flags = this.site.flagTypes;

  @bind
  isFirstFlag(flag) {
    return this.flags.indexOf(flag) === 1;
  }

  @bind
  isLastFlag(flag) {
    return this.flags.indexOf(flag) === this.flags.length - 1;
  }

  @action
  async moveFlagCallback(flag, direction) {
    const fallbackFlags = [...this.flags];

    const flags = this.flags;

    const flagIndex = flags.indexOf(flag);
    const targetFlagIndex = direction === "up" ? flagIndex - 1 : flagIndex + 1;

    const targetFlag = flags[targetFlagIndex];

    flags[flagIndex] = targetFlag;
    flags[targetFlagIndex] = flag;

    this.flags = flags;

    try {
      await ajax(`/admin/config/flags/${flag.id}/reorder/${direction}`, {
        type: "PUT",
      });
    } catch (error) {
      this.flags = fallbackFlags;
      return popupAjaxError(error);
    }
  }

  @action
  async deleteFlagCallback(flag) {
    try {
      await ajax(`/admin/config/flags/${flag.id}`, {
        type: "DELETE",
      });

      removeValueFromArray(this.flags, flag);
    } catch (error) {
      popupAjaxError(error);
    }
  }

  <template>
    <div class="container admin-flags">
      <table class="d-table admin-flags__items">
        <thead class="d-table__header">
          <th class="d-table__header-cell">{{i18n
              "admin.config_areas.flags.description"
            }}</th>
          <th class="d-table__header-cell">{{i18n
              "admin.config_areas.flags.enabled"
            }}</th>
        </thead>
        <tbody class="d-table__body">
          {{#each this.flags as |flag|}}
            <AdminFlagItem
              @deleteFlagCallback={{this.deleteFlagCallback}}
              @flag={{flag}}
              @isFirstFlag={{this.isFirstFlag flag}}
              @isLastFlag={{this.isLastFlag flag}}
              @moveFlagCallback={{this.moveFlagCallback}}
            />
          {{/each}}
        </tbody>
      </table>
    </div>
  </template>
}
