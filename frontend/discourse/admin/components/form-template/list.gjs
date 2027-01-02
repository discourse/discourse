import RowItem from "discourse/admin/components/form-template/row-item";
import { i18n } from "discourse-i18n";

const FormTemplateList = <template>
  {{#if @templates}}
    <table class="form-templates__table grid">
      <thead>
        <th class="col heading">
          {{i18n "admin.form_templates.list_table.headings.name"}}
        </th>
        <th class="col heading">
          {{i18n "admin.form_templates.list_table.headings.active_categories"}}
        </th>
        <th class="col heading sr-only">
          {{i18n "admin.form_templates.list_table.headings.actions"}}
        </th>
      </thead>
      <tbody>
        {{#each @templates as |template|}}
          <RowItem @refreshModel={{@onRefresh}} @template={{template}} />
        {{/each}}
      </tbody>
    </table>
  {{/if}}
</template>;

export default FormTemplateList;
