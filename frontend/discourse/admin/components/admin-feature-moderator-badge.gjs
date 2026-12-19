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
      <DPill
        class="admin-feature-card__badge --moderator"
        title={{i18n "admin.new_navigation.card.moderator_title"}}
        @icon="shield-halved"
        @label={{i18n "admin.new_navigation.card.moderator"}}
        @type="neutral"
      />
    {{/if}}
  </template>
}
