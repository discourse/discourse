import AdminAreaSettings from "discourse/admin/components/admin-area-settings";

export default <template>
  <AdminAreaSettings
    @adminSettingsFilterChangedCallback={{@controller.adminSettingsFilterChangedCallback}}
    @area="api_keys"
    @filter={{@controller.filter}}
    @path="/admin/api/keys/settings"
  />
</template>
