import AdminEmailStyleForm from "discourse/admin/components/admin-email-style-form";
import PluginOutlet from "discourse/components/plugin-outlet";

export default <template>
  <PluginOutlet @name="admin-customize-email-style-edit">
    <AdminEmailStyleForm
      @fieldName={{@controller.fieldName}}
      @styles={{@controller.model}}
    />
  </PluginOutlet>
</template>
