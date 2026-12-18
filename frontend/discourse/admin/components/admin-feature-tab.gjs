import Component from "@glimmer/component";
import { service } from "@ember/service";
import { adminIaForm } from "discourse/admin/lib/admin-ia-forms";
import DButton from "discourse/ui-kit/d-button";
import { i18n } from "discourse-i18n";

// Spike: a list tab of a feature page is today's page for that list,
// embedded, or a button that opens it. Its settings, if it has any, are a
// section of the feature's Settings tab.
export default class AdminFeatureTab extends Component {
  @service adminFeatureLists;

  setCount = (count) => {
    this.adminFeatureLists.setCount(
      `${this.args.item.id}/${this.args.tab.id}`,
      count
    );
  };

  get form() {
    return adminIaForm(this.args.item, this.args.tab);
  }

  // The feature's header already shows its description.
  get description() {
    const { description } = this.args.tab;
    return description === this.args.item?.description ? null : description;
  }

  get hasPage() {
    return (
      !this.form?.embedsPage &&
      Boolean(this.args.tab.route || this.args.tab.href)
    );
  }

  <template>
    <div class="admin-feature-tab" data-tab-id={{@tab.id}}>
      {{#if this.description}}
        <p class="admin-feature-tab__description">{{this.description}}</p>
      {{/if}}

      {{#if this.hasPage}}
        <DButton
          class="btn-default admin-feature-tab__page"
          @href={{@tab.href}}
          @icon="arrow-right"
          @route={{@tab.route}}
          @routeModels={{@tab.routeModels}}
          @translatedLabel={{i18n
            "admin.new_navigation.tab.manage"
            name=(or @pageName @tab.name)
          }}
        />
      {{/if}}

      {{#if this.form}}
        <div class={{if this.form.embedsPage "admin-feature-tab__page-embed"}}>
          <this.form.component
            @onChangeQueryParams={{@onChangeQueryParams}}
            @onCount={{this.setCount}}
            @queryParams={{@queryParams}}
          />
        </div>
      {{/if}}
    </div>
  </template>
}
