import AdminMemberOnboarding from "discourse/admin/components/admin-member-onboarding";
import DBreadcrumbsItem from "discourse/ui-kit/d-breadcrumbs-item";
import DPageHeader from "discourse/ui-kit/d-page-header";
import { i18n } from "discourse-i18n";

export default <template>
  <div class="admin-config-page">
    <DPageHeader
      @descriptionLabel={{i18n
        "admin.config.member_onboarding.header_description"
      }}
      @hideTabs={{true}}
      @titleLabel={{i18n "admin.config.member_onboarding.title"}}
    >
      <:breadcrumbs>
        <DBreadcrumbsItem @label={{i18n "admin_title"}} @path="/admin" />
        <DBreadcrumbsItem
          @label={{i18n "admin.config.member_onboarding.title"}}
          @path="/admin/config/member-onboarding"
        />
      </:breadcrumbs>
    </DPageHeader>
    <div class="admin-config-area">
      <div class="admin-config-area__primary-content">
        <AdminMemberOnboarding @model={{@model}} />
      </div>
    </div>
  </div>
</template>
