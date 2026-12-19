import Component from "@glimmer/component";
import { service } from "@ember/service";
import DEmptyState from "discourse/ui-kit/d-empty-state";
import { i18n } from "discourse-i18n";

// Spike: renders an embedded page only when the current user has every
// `@permissions` flag (e.g. can_see_ip), like today's route guards.
export default class AdminFeatureAllowed extends Component {
  @service currentUser;

  get allowed() {
    return this.args.permissions.every((flag) => this.currentUser?.[flag]);
  }

  <template>
    {{#if this.allowed}}
      {{yield}}
    {{else}}
      <DEmptyState
        class="admin-feature-tab__not-allowed"
        @icon="lock"
        @identifier="admin-feature-not-allowed"
        @title={{i18n "admin.new_navigation.tab.not_allowed"}}
      />
    {{/if}}
  </template>
}
