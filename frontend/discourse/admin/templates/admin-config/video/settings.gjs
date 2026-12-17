import AdminAreaSettings from "discourse/admin/components/admin-area-settings";

export default <template>
  <AdminAreaSettings
    @adminSettingsFilterChangedCallback={{@controller.adminSettingsFilterChangedCallback}}
    @area="video"
    @filter={{@controller.filter}}
    @path="/admin/config/video/settings"
  />
</template>
