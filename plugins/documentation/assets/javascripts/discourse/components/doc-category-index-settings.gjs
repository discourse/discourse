import Component from "@glimmer/component";
import { service } from "@ember/service";
import lazyComponent from "discourse/lib/lazy-component";
import { i18n } from "discourse-i18n";

const DocCategoryIndexTab = lazyComponent(
  () => import("./doc-category-index-tab.gjs")
);

export default class DocCategoryIndexSettings extends Component {
  static shouldRender({ category, categoryType }, { siteSettings }) {
    return (
      categoryType === "documentation" &&
      category?.categoryTypes?.documentation &&
      siteSettings.documentation_index_editor &&
      (siteSettings.documentation_enabled || category.isNew)
    );
  }

  @service currentUser;

  <template>
    {{#if this.currentUser.admin}}
      <DocCategoryIndexTab
        @category={{@outletArgs.category}}
        @form={{@outletArgs.form}}
        @registerAfterReset={{@outletArgs.registerAfterReset}}
        @registerValidator={{@outletArgs.registerValidator}}
        @transientData={{@outletArgs.transientData}}
      />
    {{else}}
      <p>{{i18n "documentation.setup.admin_only"}}</p>
    {{/if}}
  </template>
}
