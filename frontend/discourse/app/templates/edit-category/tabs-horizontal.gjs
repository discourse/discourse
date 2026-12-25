import Component from "@glimmer/component";
import { concat } from "@ember/helper";
import BackButton from "discourse/components/back-button";
import BreadCrumbs from "discourse/components/bread-crumbs";
import EditCategoryTab from "discourse/components/edit-category-tab";
import { registeredEditCategoryTabs } from "discourse/lib/edit-category-tabs";
import DPageHeader from "discourse/ui-kit/d-page-header";
import DToggleSwitch from "discourse/ui-kit/d-toggle-switch";

export default class EditCategoryTabsHorizontalTemplate extends Component {
  get visiblePrimaryTabs() {
    return registeredEditCategoryTabs.filter(
      (tab) =>
        tab.primary && this.evaluateTabCondition(tab, this.args.controller)
    );
  }

  get hasPrimaryTabs() {
    return (
      this.visiblePrimaryTabs.length > 0 ||
      this.args.controller.dynamicCategoryTypeTabs.length > 0
    );
  }

  evaluateTabCondition(tab, controller) {
    if (!tab.condition) {
      return true;
    }
    return tab.condition({
      category: controller.model,
      siteSettings: controller.siteSettings,
    });
  }

  <template>
    {{#if (and @controller.site.desktopView @controller.model.id)}}
      <BackButton
        @label="category.back"
        @model={{concat @controller.parentParams.slug "/" @controller.model.id}}
        @route="discovery.category"
      />
    {{/if}}
    <DPageHeader
      ...attributes
      @collapseActionsOnMobile={{false}}
      @showDrawer={{true}}
      @titleLabel={{@controller.baseTitle}}
    >

      <:actions>
        {{#unless @controller.isManagedEdit}}
          <DToggleSwitch
            class="category-show-advanced-tabs-toggle"
            @label="category.show_advanced"
            @state={{@controller.showAdvancedTabs}}
            {{on "click" @controller.toggleAdvancedTabs}}
          />
        {{/unless}}
      </:actions>
      <:tabs>
        {{#let
          (component
            EditCategoryTab
            onSelect=@controller.navigateToTab
            selectedTab=@controller.selectedTab
          )
          as |Tab|
        }}
          {{#if @controller.isManagedEdit}}
            {{#each @controller.managedTabs as |tab|}}
              <Tab @tab={{tab}} />
            {{/each}}
          {{else}}
            {{#if (or @controller.showAdvancedTabs this.hasPrimaryTabs)}}
              <Tab @tab="general" />
              {{#each this.visiblePrimaryTabs as |pluginTab|}}
                <Tab @tab={{pluginTab.id}} @tabTitle={{pluginTab.name}} />
              {{/each}}
              {{#each @controller.dynamicCategoryTypeTabs as |dynamicTab|}}
                <Tab @tab={{dynamicTab.id}} @tabTitle={{dynamicTab.name}} />
              {{/each}}
            {{/if}}

            {{#if @controller.showAdvancedTabs}}
              <Tab @tab="security" />
              <Tab @tab="settings" />
              <Tab @tab="moderation" />
              <Tab @tab="images" />
              <Tab @tab="topic-template" />
              {{#if @controller.siteSettings.tagging_enabled}}
                <Tab @tab="tags" />
              {{/if}}
              {{#if @controller.siteSettings.content_localization_enabled}}
                <Tab @tab="localizations" />
              {{/if}}
              {{#each registeredEditCategoryTabs as |pluginTab|}}
                {{#unless pluginTab.primary}}
                  {{#if (this.evaluateTabCondition pluginTab @controller)}}
                    <Tab @tab={{pluginTab.id}} @tabTitle={{pluginTab.name}} />
                  {{/if}}
                {{/unless}}
              {{/each}}
            {{/if}}
          {{/if}}
        {{/let}}
      </:tabs>
      <:drawer>
        {{#if @controller.model.id}}
          <BreadCrumbs
            @categories={{@controller.breadcrumbCategories}}
            @category={{@controller.model}}
            @editingCategory={{true}}
            @editingCategoryTab={{@controller.selectedTab}}
            @noSubcategories={{@controller.model.noSubcategories}}
          />
        {{/if}}
      </:drawer>
    </DPageHeader>
  </template>
}
