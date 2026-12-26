import AdminEmailServerSettings from "discourse/admin/components/admin-email-server-settings";

export default <template>
  <AdminEmailServerSettings
    @deliveryMethod={{@controller.delivery_method}}
    @settings={{@controller.model.settings}}
  />
</template>
