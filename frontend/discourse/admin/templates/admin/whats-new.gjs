import AdminPageBreadcrumbs from "discourse/admin/components/admin-page-breadcrumbs";
import AdminWhatsNewVersion from "discourse/admin/components/admin-whats-new-version";
import DashboardNewFeatures from "discourse/admin/components/dashboard-new-features";
import DPageHeader from "discourse/ui-kit/d-page-header";
import { i18n } from "discourse-i18n";

export default <template>
  <DPageHeader
    @descriptionLabel={{i18n "admin.config.whats_new.header_description"}}
    @hideTabs={{true}}
    @learnMoreUrl="https://releases.discourse.org/"
    @titleLabel={{i18n "admin.config.whats_new.title"}}
  >
    <:breadcrumbs>
      <AdminPageBreadcrumbs
        @label={{i18n "admin.config.whats_new.title"}}
        @path="/admin/whats-new"
      />
    </:breadcrumbs>
    <:actions as |actions|>
      <actions.Primary
        @action={{@controller.checkForUpdates}}
        @label="admin.new_features.check_for_updates"
      />
    </:actions>
  </DPageHeader>

  <div class="admin-container admin-config-page__main-area">
    <div class="admin-config-area">
      {{#if @controller.showsVersion}}
        <AdminWhatsNewVersion />
      {{/if}}
      <DashboardNewFeatures
        @onCheckForFeatures={{@controller.bindCheckFeatures}}
        @scrollTo={{@controller.scrollTo}}
      />
    </div>
  </div>
</template>
