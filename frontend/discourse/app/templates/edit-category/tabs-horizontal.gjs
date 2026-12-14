import Component from "@glimmer/component";
import { concat } from "@ember/helper";
import { action } from "@ember/object";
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

  @action
  selectTab(tab) {
    this.args.controller.selectedTab = tab;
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
        {{#if @controller.isManagedEdit}}
          {{#each @controller.managedTabs as |tab|}}
            <EditCategoryTab
              @onSelect={{this.selectTab}}
              @params={{@controller.parentParams}}
              @selectedTab={{@controller.selectedTab}}
              @tab={{tab}}
            />
          {{/each}}
        {{else if @controller.showAdvancedTabs}}
          <EditCategoryTab
            @onSelect={{this.selectTab}}
            @params={{@controller.parentParams}}
            @selectedTab={{@controller.selectedTab}}
            @tab="general"
          />
          {{#each registeredEditCategoryTabs as |pluginTab|}}
            {{#if pluginTab.primary}}
              {{#if (this.evaluateTabCondition pluginTab @controller)}}
                <EditCategoryTab
                  @onSelect={{this.selectTab}}
                  @params={{@controller.parentParams}}
                  @selectedTab={{@controller.selectedTab}}
                  @tab={{pluginTab.id}}
                  @tabTitle={{pluginTab.name}}
                />
              {{/if}}
            {{/if}}
          {{/each}}
          {{#each @controller.dynamicCategoryTypeTabs as |dynamicTab|}}
            <EditCategoryTab
              @onSelect={{this.selectTab}}
              @params={{@controller.parentParams}}
              @selectedTab={{@controller.selectedTab}}
              @tab={{dynamicTab.id}}
              @tabTitle={{dynamicTab.name}}
            />
          {{/each}}
          <EditCategoryTab
            @onSelect={{this.selectTab}}
            @params={{@controller.parentParams}}
            @selectedTab={{@controller.selectedTab}}
            @tab="security"
          />
          <EditCategoryTab
            @onSelect={{this.selectTab}}
            @params={{@controller.parentParams}}
            @selectedTab={{@controller.selectedTab}}
            @tab="settings"
          />
          <EditCategoryTab
            @onSelect={{this.selectTab}}
            @params={{@controller.parentParams}}
            @selectedTab={{@controller.selectedTab}}
            @tab="moderation"
          />
          <EditCategoryTab
            @onSelect={{this.selectTab}}
            @params={{@controller.parentParams}}
            @selectedTab={{@controller.selectedTab}}
            @tab="images"
          />
          <EditCategoryTab
            @onSelect={{this.selectTab}}
            @params={{@controller.parentParams}}
            @selectedTab={{@controller.selectedTab}}
            @tab="topic-template"
          />
          {{#if @controller.siteSettings.tagging_enabled}}
            <EditCategoryTab
              @onSelect={{this.selectTab}}
              @params={{@controller.parentParams}}
              @selectedTab={{@controller.selectedTab}}
              @tab="tags"
            />
          {{/if}}

          {{#if @controller.siteSettings.content_localization_enabled}}
            <EditCategoryTab
              @onSelect={{this.selectTab}}
              @params={{@controller.parentParams}}
              @selectedTab={{@controller.selectedTab}}
              @tab="localizations"
            />
          {{/if}}

          {{#each registeredEditCategoryTabs as |pluginTab|}}
            {{#unless pluginTab.primary}}
              {{#if (this.evaluateTabCondition pluginTab @controller)}}
                <EditCategoryTab
                  @onSelect={{this.selectTab}}
                  @params={{@controller.parentParams}}
                  @selectedTab={{@controller.selectedTab}}
                  @tab={{pluginTab.id}}
                  @tabTitle={{pluginTab.name}}
                />
              {{/if}}
            {{/unless}}
          {{/each}}
        {{else if this.hasPrimaryTabs}}
          <EditCategoryTab
            @onSelect={{this.selectTab}}
            @params={{@controller.parentParams}}
            @selectedTab={{@controller.selectedTab}}
            @tab="general"
          />
          {{#each this.visiblePrimaryTabs as |pluginTab|}}
            <EditCategoryTab
              @onSelect={{this.selectTab}}
              @params={{@controller.parentParams}}
              @selectedTab={{@controller.selectedTab}}
              @tab={{pluginTab.id}}
              @tabTitle={{pluginTab.name}}
            />
          {{/each}}
          {{#each @controller.dynamicCategoryTypeTabs as |dynamicTab|}}
            <EditCategoryTab
              @onSelect={{this.selectTab}}
              @params={{@controller.parentParams}}
              @selectedTab={{@controller.selectedTab}}
              @tab={{dynamicTab.id}}
              @tabTitle={{dynamicTab.name}}
            />
          {{/each}}
        {{/if}}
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
