import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { LinkTo } from "@ember/routing";
import { service } from "@ember/service";
import AdminFeatureGrid from "discourse/admin/components/admin-feature-grid";
import { listedAdminIaSections } from "discourse/admin/lib/admin-ia-registry";
import DBreadcrumbsItem from "discourse/ui-kit/d-breadcrumbs-item";
import DEmptyState from "discourse/ui-kit/d-empty-state";
import DFilterInput from "discourse/ui-kit/d-filter-input";
import DPageHeader from "discourse/ui-kit/d-page-header";
import DIcon from "discourse/ui-kit/helpers/d-icon";
import { i18n } from "discourse-i18n";

function matches(item, filter) {
  return [
    item.name,
    item.description,
    ...(item.tabs ?? []).map((tab) => tab.name),
  ]
    .join(" ")
    .toLowerCase()
    .includes(filter);
}

export default class AdminFeaturesIndex extends Component {
  @service currentUser;

  @tracked filter = "";

  updateFilter = (event) => {
    this.filter = event.target.value;
  };

  clearFilter = () => (this.filter = "");

  get sections() {
    const filter = this.filter.trim().toLowerCase();
    const sections = listedAdminIaSections(this.currentUser);
    if (!filter) {
      return sections;
    }
    return sections
      .map((section) => ({
        ...section,
        items: section.items.filter((item) => matches(item, filter)),
      }))
      .filter((section) => section.items.length);
  }

  <template>
    <DPageHeader
      @hideTabs={{true}}
      @titleLabel={{i18n "admin.new_navigation.features.title"}}
    >
      <:breadcrumbs>
        <DBreadcrumbsItem @label={{i18n "admin_title"}} @path="/admin" />
        <DBreadcrumbsItem
          @label={{i18n "admin.new_navigation.features.title"}}
          @path="/admin/features"
        />
      </:breadcrumbs>
    </DPageHeader>

    <div class="admin-feature-list">
      <DFilterInput
        class="admin-feature-list__filter"
        placeholder={{i18n "admin.new_navigation.features.filter_placeholder"}}
        @containerClass="admin-nav-filter"
        @filterAction={{this.updateFilter}}
        @icons={{hash left="magnifying-glass"}}
        @onClearInput={{this.clearFilter}}
        @value={{this.filter}}
      />

      {{#each this.sections as |featureSection|}}
        <section class="admin-feature-list__section">
          <h2 class="admin-feature-list__section-title">
            {{DIcon featureSection.icon}}
            <LinkTo
              @model={{featureSection.id}}
              @route="adminFeatures.section"
            >{{featureSection.name}}</LinkTo>
          </h2>
          <AdminFeatureGrid
            @items={{featureSection.items}}
            @sectionId={{featureSection.id}}
          />
        </section>
      {{else}}
        <DEmptyState
          class="admin-feature-list__empty"
          @icon="magnifying-glass"
          @identifier="admin-features-no-results"
          @title={{i18n "admin.new_navigation.features.no_results"}}
        />
      {{/each}}
    </div>
  </template>
}
