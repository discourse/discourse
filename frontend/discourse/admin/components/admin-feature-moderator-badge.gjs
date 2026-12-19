import Component from "@glimmer/component";
import { service } from "@ember/service";
import DPill from "discourse/ui-kit/d-pill";
import { i18n } from "discourse-i18n";

// Spike: tells admins which features moderators can use too.
export default class AdminFeatureModeratorBadge extends Component {
  @service currentUser;

  get shown() {
    return this.currentUser?.admin && this.args.item.moderator;
  }

  <template>
    {{#if this.shown}}
      {{! In the page header the pill sits inside the h1: screen readers get
          the sentence, not "Users Moderators" }}
      <DPill
        aria-hidden="true"
        class="admin-feature-moderator-badge"
        title={{i18n "admin.new_navigation.card.moderator_title"}}
        @icon="shield-halved"
        @label={{i18n "admin.new_navigation.card.moderator"}}
        @type="neutral"
      />
      <span class="sr-only">{{i18n
          "admin.new_navigation.card.moderator_title"
        }}</span>
    {{/if}}
  </template>
}
