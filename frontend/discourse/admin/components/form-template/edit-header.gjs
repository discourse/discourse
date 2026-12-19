import Component from "@glimmer/component";
import { service } from "@ember/service";
import { adminPageRoute } from "discourse/admin/lib/admin-detail-routes";
import BackButton from "discourse/components/back-button";
import DNavItem from "discourse/ui-kit/d-nav-item";
import DPageHeader from "discourse/ui-kit/d-page-header";

export default class FormTemplateEditHeader extends Component {
  @service siteSettings;

  get listRoute() {
    return this.#route("adminCustomizeFormTemplates.index");
  }

  get editRoute() {
    return this.#route("adminCustomizeFormTemplates.edit").route;
  }

  get translationsRoute() {
    return this.#route("adminCustomizeFormTemplates.translations").route;
  }

  #route(name) {
    return adminPageRoute(name, [], this.siteSettings);
  }

  <template>
    <BackButton
      @label="admin.form_templates.back"
      @models={{this.listRoute.models}}
      @route={{this.listRoute.route}}
    />
    {{#if @template.id}}
      <DPageHeader
        class="form-templates__edit-header"
        @hideTabs={{if
          this.siteSettings.content_localization_enabled
          false
          true
        }}
        @shouldDisplay={{true}}
        @titleLabel={{@template.name}}
      >
        <:tabs>
          <DNavItem
            class="form-templates__tab-template"
            @label="admin.form_templates.tabs.template"
            @route={{this.editRoute}}
            @routeParam={{@template.id}}
          />
          <DNavItem
            class="form-templates__tab-translations"
            @label="admin.form_templates.tabs.translations"
            @route={{this.translationsRoute}}
            @routeParam={{@template.id}}
          />
        </:tabs>
      </DPageHeader>
    {{/if}}
  </template>
}
