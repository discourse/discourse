import AdminPageBreadcrumbs from "discourse/admin/components/admin-page-breadcrumbs";
import PluginOutlet from "discourse/components/plugin-outlet";
import DPageHeader from "discourse/ui-kit/d-page-header";
import { i18n } from "discourse-i18n";

export default <template>
  <div class="admin-webhooks admin-config-page">
    <DPageHeader
      @descriptionLabel={{i18n "admin.config.webhooks.header_description"}}
      @hideTabs={{true}}
      @titleLabel={{i18n "admin.config.webhooks.title"}}
    >
      <:breadcrumbs>
        <AdminPageBreadcrumbs
          @label={{i18n "admin.config.webhooks.title"}}
          @path="/admin/api/web_hooks"
          @route="adminWebHooks"
        />
      </:breadcrumbs>
      <:actions as |actions|>
        <actions.Primary
          @label="admin.web_hooks.add"
          @route="adminWebHooks.new"
        />
      </:actions>
    </DPageHeader>

    <div class="admin-container admin-config-page__main-area">
      <PluginOutlet
        @deprecated={{hash
          since="2026.12.0"
          message="The admin-web-hooks outlet will be removed when webhooks move to the Developers › Webhooks feature of the new admin navigation."
        }}
        @name="admin-web-hooks"
      >
        {{outlet}}
      </PluginOutlet>
    </div>
  </div>
</template>
