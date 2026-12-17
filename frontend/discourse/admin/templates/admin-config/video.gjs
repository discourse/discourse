import DBreadcrumbsItem from "discourse/ui-kit/d-breadcrumbs-item";
import DNavItem from "discourse/ui-kit/d-nav-item";
import DPageHeader from "discourse/ui-kit/d-page-header";
import { i18n } from "discourse-i18n";

export default <template>
  <DPageHeader
    @descriptionLabel={{i18n "admin.config.video.header_description"}}
    @titleLabel={{i18n "admin.config.video.title"}}
  >
    <:breadcrumbs>
      <DBreadcrumbsItem @label={{i18n "admin_title"}} @path="/admin" />
      <DBreadcrumbsItem
        @label={{i18n "admin.config.video.title"}}
        @path="/admin/config/video"
      />
    </:breadcrumbs>
    <:actions as |actions|>
      <actions.Primary
        class="admin-video__add-provider"
        @label="admin.config.video.add_provider"
        @route="adminConfig.video.new"
      />
    </:actions>
    <:tabs>
      <DNavItem
        class="admin-video-tabs__providers"
        @label="admin.config.video.tabs.providers"
        @route="adminConfig.video.index"
      />
      <DNavItem
        class="admin-video-tabs__settings"
        @label="settings"
        @route="adminConfig.video.settings"
      />
    </:tabs>
  </DPageHeader>

  <div class="admin-container admin-config-page__main-area">
    {{outlet}}
  </div>
</template>
