import Component from "@glimmer/component";
import { action } from "@ember/object";
import { service } from "@ember/service";
import { transitionToAdminPage } from "discourse/admin/lib/admin-detail-routes";
import CustomizeFormTemplateView from "discourse/components/modal/customize-form-template-view";
import { ajax } from "discourse/lib/ajax";
import { popupAjaxError } from "discourse/lib/ajax-error";
import DButton from "discourse/ui-kit/d-button";
import dCategoryLink from "discourse/ui-kit/helpers/d-category-link";
import { i18n } from "discourse-i18n";

export default class FormTemplateRowItem extends Component {
  @service router;
  @service dialog;
  @service site;
  @service siteSettings;

  get activeCategories() {
    return this.site.categories?.filter((c) =>
      c["form_template_ids"].includes(this.args.template.id)
    );
  }

  @action
  editTemplate() {
    transitionToAdminPage(
      this.router,
      this.siteSettings,
      "adminCustomizeFormTemplates.edit",
      this.args.template.id
    );
  }

  @action
  deleteTemplate() {
    return this.dialog.deleteConfirm({
      title: i18n("admin.form_templates.delete_confirm", {
        template_name: this.args.template.name,
      }),
      didConfirm: () => {
        ajax(`/admin/customize/form-templates/${this.args.template.id}.json`, {
          type: "DELETE",
        })
          .then(() => {
            this.args.refreshModel();
          })
          .catch(popupAjaxError);
      },
    });
  }

  <template>
    <tr class="admin-list-item">
      <td class="col first">{{@template.name}}</td>
      <td class="col categories">
        {{#each this.activeCategories as |category|}}
          {{dCategoryLink category}}
        {{/each}}
      </td>
      <td class="col action">
        <DButton
          class="btn-default btn-view-template"
          @action={{fn (mut this.showViewTemplateModal) true}}
          @icon="far-eye"
          @title="admin.form_templates.list_table.actions.view"
        />
        <DButton
          class="btn-default btn-edit-template"
          @action={{this.editTemplate}}
          @icon="pencil"
          @title="admin.form_templates.list_table.actions.edit"
        />
        <DButton
          class="btn-danger btn-delete-template"
          @action={{this.deleteTemplate}}
          @icon="trash-can"
          @title="admin.form_templates.list_table.actions.delete"
        />
      </td>
    </tr>

    {{#if this.showViewTemplateModal}}
      <CustomizeFormTemplateView
        @closeModal={{fn (mut this.showViewTemplateModal) false}}
        @model={{@template}}
        @refreshModel={{@refreshModel}}
      />
    {{/if}}
  </template>
}
