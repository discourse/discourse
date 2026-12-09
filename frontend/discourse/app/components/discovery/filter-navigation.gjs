import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { LinkTo } from "@ember/routing";
import { schedule } from "@ember/runloop";
import { service } from "@ember/service";
import BulkSelectToggle from "discourse/components/bulk-select-toggle";
import FilterNavigationBuilder from "discourse/components/discovery/filter-navigation-builder";
import FilterNavigationMenu from "discourse/components/discovery/filter-navigation-menu";
import FilterNewNavigation from "discourse/components/discovery/filter-new-navigation";
import PluginOutlet from "discourse/components/plugin-outlet";
import bodyClass from "discourse/helpers/body-class";
import { bind } from "discourse/lib/decorators";
import { resettableTracked } from "discourse/lib/tracked-tools";
import { applyValueTransformer } from "discourse/lib/transformer";
import DButton from "discourse/ui-kit/d-button";
import dConcatClass from "discourse/ui-kit/helpers/d-concat-class";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import { i18n } from "discourse-i18n";

export default class DiscoveryFilterNavigation extends Component {
  @service currentUser;
  @service keyValueStore;
  @service site;
  @service siteSettings;

  @tracked
  textMode = this.keyValueStore.getItem(this.#editorModeKey) === "text";
  @resettableTracked filterQueryString = this.args.queryString;

  get showBulkSelectInNavControls() {
    const enableOnDesktop = applyValueTransformer(
      "bulk-select-in-nav-controls",
      false,
      { site: this.site }
    );

    return this.args.canBulkSelect && (this.site.mobileView || enableOnDesktop);
  }

  get builderMode() {
    return (
      this.siteSettings.enable_topic_filter_builder &&
      !this.textMode &&
      !this.queryLabel
    );
  }

  get queryLabel() {
    return this.args.queryLabel?.trim();
  }

  get #editorModeKey() {
    return `filter-editor-mode-${this.currentUser?.id ?? "anon"}`;
  }

  @bind
  setTextMode(textMode) {
    this.textMode = textMode;
    if (!textMode && this.filterQueryString !== this.args.queryString) {
      this.args.updateTopicsListQueryParams(this.filterQueryString);
    }
    this.keyValueStore.setItem(
      this.#editorModeKey,
      textMode ? "text" : "builder"
    );

    schedule("afterRender", () => {
      const selector = textMode
        ? "#topic-query-filter-input"
        : ".filter-navigation-builder__add";
      document.querySelector(selector)?.focus();
    });
  }

  @bind
  updateQueryString(newQueryString, refresh) {
    this.filterQueryString = newQueryString;

    if (refresh) {
      this.args.updateTopicsListQueryParams(newQueryString);
    }
  }

  <template>
    {{bodyClass "navigation-filter"}}

    <section class="navigation-container">
      <div
        class={{dConcatClass
          "topic-query-filter"
          (if this.builderMode "--builder")
        }}
      >
        {{#if this.showBulkSelectInNavControls}}
          <div class="topic-query-filter__bulk-action-btn">
            <BulkSelectToggle @bulkSelectHelper={{@bulkSelectHelper}} />
          </div>
        {{/if}}

        {{#if this.queryLabel}}
          <LinkTo
            class="topic-query-filter__query"
            @query={{hash q="" query_label=""}}
            @route="discovery.filter"
          >
            {{dIcon "filter" class="topic-query-filter__icon"}}
            <span class="topic-query-filter__query-text">
              {{i18n "filters.filter.results_for" query=this.queryLabel}}
            </span>
            <span class="topic-query-filter__reset">
              {{i18n "filters.filter.reset"}}
            </span>
          </LinkTo>
        {{else if this.builderMode}}
          <FilterNavigationBuilder
            @initialInputValue={{this.filterQueryString}}
            @onChange={{this.updateQueryString}}
            @onEditAsText={{fn this.setTextMode true}}
            @tips={{@tips}}
          />
        {{else}}
          <FilterNavigationMenu
            @initialInputValue={{this.filterQueryString}}
            @onChange={{this.updateQueryString}}
            @tips={{@tips}}
          />
          {{#if this.siteSettings.enable_topic_filter_builder}}
            <DButton
              class="topic-query-filter__mode-toggle btn-default"
              @action={{fn this.setTextMode false}}
              @ariaLabel="filter.use_builder"
              @icon="sliders"
              @title="filter.use_builder"
            />
          {{/if}}
        {{/if}}

        {{#unless this.builderMode}}
          <PluginOutlet @name="after-filter-navigation-menu" />
        {{/unless}}
      </div>

      {{#if this.builderMode}}
        {{! the builder shares its row, so controls follow the view tabs }}
        <div class="topic-query-filter-controls">
          {{#if this.currentUser.unified_new_enabled}}
            <FilterNewNavigation @query={{@queryString}} @subset={{@subset}} />
          {{/if}}
          <div class="topic-query-filter-controls__end">
            <PluginOutlet @name="after-filter-navigation-menu" />
          </div>
        </div>
      {{else if this.currentUser.unified_new_enabled}}
        <FilterNewNavigation @query={{@queryString}} @subset={{@subset}} />
      {{/if}}
    </section>
  </template>
}
