import InfoHeader from "discourse/admin/components/form-template/info-header";
import FormTemplateList from "discourse/admin/components/form-template/list";
import DButton from "discourse/ui-kit/d-button";

export default <template>
  <div class="form-templates">
    <InfoHeader />

    <FormTemplateList
      @onRefresh={{@controller.reload}}
      @templates={{@controller.model}}
    />

    <DButton
      class="btn-primary"
      @action={{@controller.newTemplate}}
      @icon="plus"
      @label="admin.form_templates.new_template"
      @title="admin.form_templates.new_template"
    />
  </div>
</template>
