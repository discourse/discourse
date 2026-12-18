import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import Service, { service } from "@ember/service";
import EditBadgeGroupingsModal from "discourse/admin/components/modal/edit-badge-groupings";
import EditBadgeGroupingsModalReorderable from "discourse/admin/components/modal/edit-badge-groupings-reorderable";
import { ajax } from "discourse/lib/ajax";
import { popupAjaxError } from "discourse/lib/ajax-error";
import Badge from "discourse/models/badge";
import BadgeGrouping from "discourse/models/badge-grouping";
import { i18n } from "discourse-i18n";

export default class AdminBadges extends Service {
  @service modal;
  @service siteSettings;

  @tracked data;
  @tracked badges;
  @tracked badgeGroupings = [];

  get badgeTypes() {
    if (!this.data) {
      return [];
    }

    return this.data.badge_types;
  }

  get badgeTriggers() {
    if (!this.data) {
      return [];
    }

    return Object.keys(this.data.admin_badges.triggers).map((key) => {
      return {
        id: this.data.admin_badges.triggers[key],
        name: i18n("admin.badges.trigger_type." + key),
      };
    });
  }

  get protectedSystemFields() {
    if (!this.data) {
      return [];
    }

    return this.data.admin_badges.protected_system_fields;
  }

  async fetchBadges() {
    if (!this.badges) {
      try {
        this.data = await ajax("/admin/badges.json");
        this.badges = Badge.createFromJson(this.data);
        this.badgeGroupings = this.#groupBadges(this.data);
      } catch (err) {
        popupAjaxError(err);
      }
    }
  }

  @action
  editGroupings() {
    // TODO (ui-kit-reorderable-list-cleanup) drop the branch and the legacy
    // component once the change ships.
    const Modal = this.siteSettings.enable_new_reordering_controls
      ? EditBadgeGroupingsModalReorderable
      : EditBadgeGroupingsModal;

    this.modal.show(Modal, {
      model: {
        badgeGroupings: this.badgeGroupings,
        updateGroupings: (groupings) => {
          this.badgeGroupings = groupings;
        },
      },
    });
  }

  #groupBadges(data) {
    return data.badge_groupings.map((badgeGroupingJson) => {
      return BadgeGrouping.create(badgeGroupingJson);
    });
  }
}
