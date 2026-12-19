import Component from "@glimmer/component";
import { LinkTo } from "@ember/routing";
import { service } from "@ember/service";
import { adminPageRoute } from "discourse/admin/lib/admin-detail-routes";
import PluginOutlet from "discourse/components/plugin-outlet";
import { arraySortedByProperties } from "discourse/lib/array-tools";
import DButton from "discourse/ui-kit/d-button";
import DFilterControls from "discourse/ui-kit/d-filter-controls";
import dConcatClass from "discourse/ui-kit/helpers/d-concat-class";
import { i18n } from "discourse-i18n";

export default class AdminEmailTemplatesList extends Component {
  @service siteSettings;

  get editRoute() {
    return adminPageRoute("adminEmailTemplates.edit", [], this.siteSettings)
      .route;
  }

  get shownTemplates() {
    const sorted = arraySortedByProperties(this.args.templates?.content, [
      "title",
    ]);
    return this.args.showOverriddenOnly
      ? sorted.filter((template) => template.can_revert)
      : sorted;
  }

  <template>
    <PluginOutlet @name="admin-email-templates-index">
      <DFilterControls
        @array={{this.shownTemplates}}
        @inputPlaceholder={{i18n
          "admin.customize.email_templates.search_templates"
        }}
        @noResultsMessage={{i18n
          "admin.customize.email_templates.no_templates_found"
        }}
        @searchableProps={{array "title" "id"}}
        @showDropdownFilter={{false}}
        @textFilterQueryParam="filter"
      >
        <:aboveContent>
          <label class="checkbox-label">
            <input
              checked={{@showOverriddenOnly}}
              id="toggle-overridden"
              type="checkbox"
              {{on "click" @onToggleOverridden}}
            />
            {{i18n "admin.site_text.show_overriden"}}
          </label>
        </:aboveContent>
        <:content as |filteredTemplates|>
          <table class="d-table email-templates-list">
            <thead class="d-table__header">
              <tr class="d-table__row">
                <th class="d-table__header-cell">{{i18n
                    "admin.customize.email_templates.title"
                  }}</th>
                <th class="d-table__header-cell"></th>
              </tr>
            </thead>
            <tbody class="d-table__body">
              {{#each filteredTemplates as |template|}}
                <tr
                  class={{dConcatClass
                    "d-table__row"
                    "email-templates-list__row"
                    (if template.can_revert "overridden")
                  }}
                  data-template-id={{template.id}}
                >
                  <td class="d-table__cell --overview">
                    <LinkTo
                      class="d-table__overview-name admin-email-templates__name"
                      @model={{template.id}}
                      @route={{this.editRoute}}
                    >
                      {{template.title}}
                    </LinkTo>
                  </td>
                  <td class="d-table__cell --controls">
                    <div class="d-table__cell-actions">
                      <DButton
                        class="btn-default admin-email-templates__edit-button"
                        @label="admin.customize.email_templates.edit"
                        @route={{this.editRoute}}
                        @routeModels={{array template.id}}
                      />
                    </div>
                  </td>
                </tr>
              {{/each}}
            </tbody>
          </table>
        </:content>
      </DFilterControls>
    </PluginOutlet>
  </template>
}
