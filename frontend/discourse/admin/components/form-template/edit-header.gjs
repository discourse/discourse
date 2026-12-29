import Component from "@glimmer/component";
import { service } from "@ember/service";
import BackButton from "discourse/components/back-button";
import DNavItem from "discourse/ui-kit/d-nav-item";
import DPageHeader from "discourse/ui-kit/d-page-header";

export default class FormTemplateEditHeader extends Component {
  @service siteSettings;

  <template>
    <BackButton
      @label="admin.form_templates.back"
      @route="adminCustomizeFormTemplates.index"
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
            @route="adminCustomizeFormTemplates.edit"
            @routeParam={{@template.id}}
          />
          <DNavItem
            class="form-templates__tab-translations"
            @label="admin.form_templates.tabs.translations"
            @route="adminCustomizeFormTemplates.translations"
            @routeParam={{@template.id}}
          />
        </:tabs>
      </DPageHeader>
    {{/if}}
  </template>
}
