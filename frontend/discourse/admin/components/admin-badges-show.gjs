import Component from "@glimmer/component";
import { action } from "@ember/object";
import { service } from "@ember/service";
import AdminBadgeForm from "discourse/admin/components/admin-badge-form";
import AdminBadgesList from "discourse/admin/components/admin-badges-list";

export default class AdminBadgesShow extends Component {
  @service adminBadges;
  @service router;

  @action
  saved(badge, { created }) {
    if (created) {
      return this.router.transitionTo("adminBadges.show", badge.id);
    }
  }

  @action
  deleted() {
    return this.router.transitionTo("adminBadges.index");
  }

  <template>
    <AdminBadgesList @badges={{this.adminBadges.badges}} />
    {{#if @badge}}
      <AdminBadgeForm
        @badge={{@badge}}
        @onDeleted={{this.deleted}}
        @onSaved={{this.saved}}
      />
    {{/if}}
  </template>
}
