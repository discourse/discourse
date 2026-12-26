import AdminEmailStyleForm from "discourse/admin/components/admin-email-style-form";
import PluginOutlet from "discourse/components/plugin-outlet";

export default <template>
  <PluginOutlet
    @deprecated={{hash
      since="2026.12.0"
      message="The admin-customize-email-style-edit outlet will be removed when the email style editor moves to the Email settings › Appearance tab of the new admin navigation."
    }}
    @name="admin-customize-email-style-edit"
  >
    <AdminEmailStyleForm
      @fieldName={{@controller.fieldName}}
      @styles={{@controller.model}}
    />
  </PluginOutlet>
</template>
