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
      <:actions as |actions|>
        <actions.Primary
          class="admin-member-onboarding__header-add-item"
          @disabled={{or @model.full @model.saving}}
          @label="admin.config.member_onboarding.add_item"
          @route="adminConfig.memberOnboarding.new"
        />
      </:actions>
    </DPageHeader>
    <div class="admin-container admin-config-page__main-area">
      {{outlet}}
    </div>
  </div>
</template>
