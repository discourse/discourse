import getURL from "discourse/lib/get-url";
import DBreadcrumbsItem from "discourse/ui-kit/d-breadcrumbs-item";
import DNavItem from "discourse/ui-kit/d-nav-item";
import DPageHeader from "discourse/ui-kit/d-page-header";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import { i18n } from "discourse-i18n";

export default <template>
  <div class="admin-feature-item" data-feature-id={{@model.item.id}}>
    <DPageHeader
      @descriptionLabel={{@model.item.description}}
      @titleLabel={{@model.item.name}}
    >
      <:breadcrumbs>
        <DBreadcrumbsItem @label={{i18n "admin_title"}} @path="/admin" />
        <DBreadcrumbsItem @label="Features" @path="/admin/features" />
        <DBreadcrumbsItem
          @label={{@model.section.name}}
          @path="/admin/features/{{@model.section.id}}"
        />
        <DBreadcrumbsItem
          @label={{@model.item.name}}
          @path="/admin/features/{{@model.section.id}}/{{@model.item.id}}"
        />
      </:breadcrumbs>
      <:tabs>
        {{#each @model.item.tabs as |tab|}}
          <DNavItem
            class="admin-feature-item__tab"
            data-tab-id={{tab.id}}
            @i18nLabel={{tab.name}}
            @route="adminFeatures.item.tab"
            @routeParam={{tab.id}}
          />
        {{/each}}
      </:tabs>
    </DPageHeader>

    <p class="admin-feature-item__current">
      <a href={{getURL @model.item.currentHref}}>
        {{dIcon "up-right-from-square"}}
        Open the current admin page for this
      </a>
    </p>

    {{outlet}}
  </div>
</template>
