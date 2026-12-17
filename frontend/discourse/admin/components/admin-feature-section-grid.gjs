import Component from "@glimmer/component";
import { service } from "@ember/service";
import AdminFeatureGrid from "discourse/admin/components/admin-feature-grid";
import {
  MODERATION_SECTION,
  moderationGroups,
} from "discourse/lib/admin-ia-moderation";
import { i18n } from "discourse-i18n";

// Spike: a section page's features. Admins see Moderation split into what
// moderators can use and what only admins can.
export default class AdminFeatureSectionGrid extends Component {
  @service currentUser;

  get grouped() {
    return (
      this.currentUser?.admin && this.args.sectionId === MODERATION_SECTION
    );
  }

  get groups() {
    return moderationGroups(this.args.items).map((group) => ({
      ...group,
      title:
        group.id === "moderators"
          ? i18n("admin.new_navigation.moderation.moderators")
          : i18n("admin.new_navigation.moderation.admins"),
    }));
  }

  <template>
    {{#if this.grouped}}
      <p class="admin-features__note">{{i18n
          "admin.new_navigation.moderation.note"
        }}</p>
      {{#each this.groups as |group|}}
        <section
          class="admin-features__section"
          data-feature-group={{group.id}}
        >
          <h2 class="admin-features__section-title">{{group.title}}</h2>
          <AdminFeatureGrid
            @hideModeratorBadge={{eq group.id "moderators"}}
            @items={{group.items}}
            @matchesFor={{@matchesFor}}
            @sectionId={{@sectionId}}
          />
        </section>
      {{/each}}
    {{else}}
      <AdminFeatureGrid
        @items={{@items}}
        @matchesFor={{@matchesFor}}
        @sectionId={{@sectionId}}
      />
    {{/if}}
  </template>
}
