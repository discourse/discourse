import AdminPageBreadcrumbs from "discourse/admin/components/admin-page-breadcrumbs";
import PluginOutlet from "discourse/components/plugin-outlet";
import DNavItem from "discourse/ui-kit/d-nav-item";
import DPageHeader from "discourse/ui-kit/d-page-header";
import { i18n } from "discourse-i18n";

export default <template>
  <DPageHeader
    @descriptionLabel={{i18n "admin.config.api_keys.header_description"}}
    @hideTabs={{@controller.hideTabs}}
    @titleLabel={{i18n "admin.config.api_keys.title"}}
  >
    <:breadcrumbs>
      <AdminPageBreadcrumbs
        @label={{i18n "admin.config.api_keys.title"}}
        @path="/admin/api/keys"
        @route="adminApiKeys"
      />
    </:breadcrumbs>
    <:actions as |actions|>
      <actions.Primary
        @label="admin.api_keys.add"
        @route="adminApiKeys.new"
        @routeModels={{hash queryParams=@controller.newKeyQueryParams}}
      />
    </:actions>
    <:tabs>
      <DNavItem
        class="admin-api-keys-tabs__settings"
        @label="settings"
        @route="adminApiKeys.settings"
      />
      <DNavItem
        class="admin-api-keys-tabs__index"
        @label="admin.config.api_keys.title"
        @route="adminApiKeys.index"
      />
    </:tabs>
  </DPageHeader>

  <div class="admin-container admin-config-page__main-area">
    <PluginOutlet
      @deprecated={{hash
        since="2026.12.0"
        message="The admin-api-keys outlet will be removed when API keys move to the Developers › API keys feature of the new admin navigation."
      }}
      @name="admin-api-keys"
    >
      {{outlet}}
    </PluginOutlet>
  </div>
</template>
