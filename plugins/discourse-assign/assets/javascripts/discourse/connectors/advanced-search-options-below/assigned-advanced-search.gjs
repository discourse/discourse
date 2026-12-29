import Component from "@glimmer/component";
import { action } from "@ember/object";
import { service } from "@ember/service";
import legacyPickOne from "discourse/lib/legacy-pick-one";
import {
  replaceSearchTermFilter,
  searchTermFilters,
} from "discourse/lib/search";
import EmailGroupUserChooser from "discourse/select-kit/components/email-group-user-chooser";
import DSelectUser from "discourse/ui-kit/select/recipes/users/d-select-user";
import { i18n } from "discourse-i18n";

const ASSIGNED_FILTER = /^assigned:/i;

export default class AssignedAdvancedSearch extends Component {
  static shouldRender(args, { currentUser }) {
    return currentUser?.can_assign_globally;
  }

  @service siteSettings;

  get assigned() {
    const [block] = searchTermFilters(this.args.searchTerm, ASSIGNED_FILTER);
    return block?.replace(ASSIGNED_FILTER, "").toLowerCase() || null;
  }

  @action
  onChangeAssigned(value) {
    const [assignee] = value;
    this.args.onChangeSearchTerm(
      replaceSearchTermFilter(
        this.args.searchTerm,
        ASSIGNED_FILTER,
        assignee && `assigned:${assignee}`
      )
    );
  }

  <template>
    <div class="assigned-advanced-search" ...attributes>
      <div class="control-group">
        <label
          class="control-label"
          for="search-assigned-to"
          id="search-assigned-to-label"
        >
          {{i18n "search.advanced.assigned.label"}}
        </label>

        <div class="controls">
          {{! TODO (select-kit-replacement-cleanup) }}
          {{#if this.siteSettings.enable_new_select_controls}}
            <DSelectUser
              @ariaLabelledBy="search-assigned-to-label"
              @clearMode="button"
              @id="search-assigned-to"
              @includeGroups="visible"
              @onChange={{legacyPickOne this.onChangeAssigned}}
              @searchParams={{hash assignableGroups=true}}
              @value={{this.assigned}}
            />
          {{else}}
            {{! TODO (select-kit-replacement-cleanup) }}
            <EmailGroupUserChooser
              @onChange={{this.onChangeAssigned}}
              @options={{hash
                maximum=1
                excludeCurrentUser=false
                includeGroups=true
                customSearchOptions=(hash assignableGroups=true)
              }}
              @value={{this.assigned}}
            />
          {{/if}}
        </div>
      </div>
    </div>
  </template>
}
