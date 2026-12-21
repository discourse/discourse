import AdminFeatureFavorite from "discourse/admin/components/admin-feature-favorite";
import AdminFeaturePageStats from "discourse/admin/components/admin-feature-page-stats";
import AdminFeatureSectionGrid from "discourse/admin/components/admin-feature-section-grid";
import DBreadcrumbsItem from "discourse/ui-kit/d-breadcrumbs-item";
import DEmptyState from "discourse/ui-kit/d-empty-state";
import DPageHeader from "discourse/ui-kit/d-page-header";
import { i18n } from "discourse-i18n";

// A section's or group's page: its features as cards.
const AdminFeatureSectionPage = <template>
  <DPageHeader
    @descriptionLabel={{@page.description}}
    @hideTabs={{true}}
    @titleLabel={{@page.name}}
  >
    <:breadcrumbs>
      <DBreadcrumbsItem @label={{i18n "admin_title"}} @path="/admin" />
      {{#each @page.breadcrumbs as |crumb|}}
        <DBreadcrumbsItem @label={{crumb.label}} @path={{crumb.path}} />
      {{/each}}
    </:breadcrumbs>
    <:actions as |actions|>
      <AdminFeatureFavorite @actions={{actions}} />
    </:actions>
  </DPageHeader>

  <div class="admin-feature-list --section">
    {{#if @page.stats}}
      <AdminFeaturePageStats @page={{@page.id}} />
    {{/if}}
    {{#if @page.parts.length}}
      {{#each @page.parts as |part|}}
        <section
          class="admin-feature-list__section"
          data-feature-group={{part.id}}
        >
          <h2 class="admin-feature-list__section-title">{{part.title}}</h2>
          <AdminFeatureSectionGrid
            @items={{part.items}}
            @sectionId={{part.id}}
          />
        </section>
      {{/each}}
    {{else if @page.items.length}}
      <AdminFeatureSectionGrid @items={{@page.items}} @sectionId={{@page.id}} />
    {{else}}
      <DEmptyState
        @body={{i18n "admin.new_navigation.features.empty_section_body"}}
        @icon={{@page.icon}}
        @identifier="admin-feature-section-empty"
        @title={{i18n "admin.new_navigation.features.empty_section"}}
      />
    {{/if}}
  </div>
</template>;

export default AdminFeatureSectionPage;
