import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { concat } from "@ember/helper";
import { action } from "@ember/object";
import { trackedArray } from "@ember/reactive/collections";
import { service } from "@ember/service";
import AdminPageBreadcrumbs from "discourse/admin/components/admin-page-breadcrumbs";
import ReseedModal from "discourse/admin/components/modal/reseed";
import SiteTextSummary from "discourse/admin/components/site-text-summary";
import SiteTextThemeSelector from "discourse/admin/components/site-text-theme-selector";
import { adminPageRoute } from "discourse/admin/lib/admin-detail-routes";
import { popupAjaxError } from "discourse/lib/ajax-error";
import discourseDebounce from "discourse/lib/debounce";
import ComboBox from "discourse/select-kit/components/combo-box";
import DButton from "discourse/ui-kit/d-button";
import DConditionalLoadingSpinner from "discourse/ui-kit/d-conditional-loading-spinner";
import DFilterControls from "discourse/ui-kit/d-filter-controls";
import DFilterInput from "discourse/ui-kit/d-filter-input";
import DLoadMore from "discourse/ui-kit/d-load-more";
import DPageHeader from "discourse/ui-kit/d-page-header";
import DPageSubheader from "discourse/ui-kit/d-page-subheader";
import DSelect from "discourse/ui-kit/select/d-select";
import DSelectLocale from "discourse/ui-kit/select/recipes/locales/d-select-locale";
import { selectOption } from "discourse/ui-kit/select/select-engine";
import { i18n } from "discourse-i18n";

const isOn = (value) => [true, "true"].includes(value);

// The filters live in the caller's query params (`@queryParams`, keyed by URL
// name) and change through `@onChangeQueryParams`. `@embedded` (a feature
// tab, which has its own header): Reseed as a subheader action.
export default class AdminSiteTexts extends Component {
  @service modal;
  @service router;
  @service siteSettings;
  @service store;

  @tracked model;
  @tracked searching = false;
  @tracked canLoadMore = true;

  #lastSearch = this.q;
  #page = 0;
  #results = trackedArray();
  #searchRequestId = 0;

  constructor() {
    super(...arguments);
    this.resetSearch();
  }

  get q() {
    return this.args.queryParams.q;
  }

  get themeId() {
    return this.args.queryParams.theme_id ?? null;
  }

  get activeFilterCount() {
    return [
      this.themeId,
      this.resolvedOverridden,
      this.resolvedOutdated,
      this.resolvedOnlySelectedLocale,
      this.resolvedUntranslated,
    ].filter(Boolean).length;
  }

  get hasActiveFilters() {
    return this.activeFilterCount > 0;
  }

  get filterLabel() {
    return this.hasActiveFilters
      ? i18n("admin.site_text.filters_active", {
          count: this.activeFilterCount,
        })
      : i18n("admin.site_text.filters");
  }

  get availableThemes() {
    return this.extras.themes ?? [];
  }

  /** The themes, named with their id because several can share a name. */
  get themeOptions() {
    return this.availableThemes.map((theme) =>
      selectOption(theme, { label: `${theme.name} #${theme.id}` })
    );
  }

  get siteTexts() {
    return this.#results.flat();
  }

  get extras() {
    return this.model?.extras ?? {};
  }

  get resolvedOverridden() {
    return isOn(this.args.queryParams.overridden);
  }

  get resolvedOutdated() {
    return isOn(this.args.queryParams.outdated);
  }

  get resolvedUntranslated() {
    return isOn(this.args.queryParams.untranslated);
  }

  get resolvedOnlySelectedLocale() {
    return isOn(this.args.queryParams.onlySelectedLocale);
  }

  get resolvedLocale() {
    return this.args.queryParams.locale ?? this.siteSettings.default_locale;
  }

  get showUntranslated() {
    return (
      this.siteSettings.admin_allow_filter_untranslated_text &&
      this.resolvedLocale !== "en"
    );
  }

  get availableLocales() {
    return this.siteSettings.available_locales;
  }

  resetSearch() {
    this.#page = 0;
    this.#results.length = 0;
    this.canLoadMore = true;
    this.searching = true;
    this.#performSearch();
  }

  @action
  edit(siteText) {
    const { route, models } = adminPageRoute(
      "adminSiteText.edit",
      [siteText.get("id")],
      this.siteSettings
    );
    this.router.transitionTo(route, ...models, {
      queryParams: {
        locale: this.resolvedLocale,
        theme_id: this.themeId,
      },
    });
  }

  @action
  toggleOverridden() {
    this.#change({ overridden: this.resolvedOverridden ? null : true });
  }

  @action
  toggleOutdated() {
    this.#change({ outdated: this.resolvedOutdated ? null : true });
  }

  @action
  toggleUntranslated() {
    this.#change({ untranslated: this.resolvedUntranslated ? null : true });
  }

  @action
  toggleOnlySelectedLocale() {
    this.#change({
      onlySelectedLocale: this.resolvedOnlySelectedLocale ? null : true,
    });
  }

  @action
  resetFilters() {
    this.#change({
      theme_id: null,
      overridden: null,
      outdated: null,
      untranslated: null,
      onlySelectedLocale: null,
    });
  }

  @action
  updateSearch(event) {
    const q = event.target.value;
    this.args.onChangeQueryParams({ q });
    if (q !== this.#lastSearch) {
      this.#lastSearch = q;
      discourseDebounce(this, this.resetSearch, 400);
    }
  }

  @action
  updateTheme(value) {
    this.#change({ theme_id: value });
  }

  @action
  updateLocale(value) {
    this.#change({ locale: value });
  }

  @action
  loadMore() {
    if (this.searching || !this.canLoadMore) {
      return;
    }
    this.#page += 1;
    this.searching = true;
    this.#performSearch();
  }

  @action
  showReseedModal() {
    this.modal.show(ReseedModal);
  }

  #change(params) {
    this.args.onChangeQueryParams(params);
    this.resetSearch();
  }

  async #performSearch() {
    const requestId = ++this.#searchRequestId;
    try {
      const model = await this.store.find("site-text", {
        q: this.q,
        theme_id: this.themeId,
        overridden: this.resolvedOverridden,
        outdated: this.resolvedOutdated,
        locale: this.resolvedLocale,
        untranslated: this.resolvedUntranslated,
        only_selected_locale: this.resolvedOnlySelectedLocale,
        page: this.#page,
      });

      if (requestId !== this.#searchRequestId || this.isDestroying) {
        return;
      }

      this.model = model;
      if (this.#page === 0) {
        this.#results.length = 0;
      }

      this.#results.push(this.model.content);
      this.canLoadMore = this.model.extras?.has_more ?? false;
    } catch (error) {
      this.canLoadMore = false;
      popupAjaxError(error);
    } finally {
      if (requestId === this.#searchRequestId && !this.isDestroying) {
        this.searching = false;
      }
    }
  }

  <template>
    {{#if @embedded}}
      <DPageSubheader>
        <:actions as |actions|>
          <actions.Default
            @action={{this.showReseedModal}}
            @icon="arrows-rotate"
            @label="admin.reseed.action.label"
            @title="admin.reseed.action.title"
          />
        </:actions>
      </DPageSubheader>
    {{else}}
      <DPageHeader
        @descriptionLabel={{i18n "admin.config.site_texts.header_description"}}
        @hideTabs={{true}}
        @titleLabel={{i18n "admin.config.site_texts.title"}}
      >
        <:breadcrumbs>
          <AdminPageBreadcrumbs
            @label={{i18n "admin.config.site_texts.title"}}
            @path="/admin/customize/site_texts"
          />
        </:breadcrumbs>
        <:actions as |actions|>
          <actions.Default
            @action={{this.showReseedModal}}
            @icon="arrows-rotate"
            @label="admin.reseed.action.label"
            @title="admin.reseed.action.title"
          />
        </:actions>
      </DPageHeader>
    {{/if}}

    <div class="search-area">
      <DFilterControls
        @additionalFiltersActive={{this.hasActiveFilters}}
        @filterDropdownsExpanded={{this.hasActiveFilters}}
        @forceShowDropdownFilterToggle={{true}}
        @showNoResults={{false}}
        @showResetButton={{false}}
        @showTextFilter={{false}}
        @toggleLabel={{this.filterLabel}}
      >
        <:inlineFilters>
          <div class="site-texts__search">
            <label for="site-text-search">{{i18n
                "admin.site_text.search_label"
              }}</label>
            <DFilterInput
              class="no-blur site-text-search"
              id="site-text-search"
              placeholder={{i18n "admin.site_text.search"}}
              @filterAction={{this.updateSearch}}
              @icons={{hash left="magnifying-glass"}}
              @value={{this.q}}
            />
          </div>
          <div class="site-texts__language">
            <label id="site-text-language-label">{{i18n
                "admin.site_text.locale"
              }}</label>
            {{! TODO (select-kit-replacement-cleanup): Remove the legacy branch after rollout. }}
            {{#if this.siteSettings.enable_new_select_controls}}
              <DSelectLocale
                class="locale-search"
                @ariaLabelledBy="site-text-language-label"
                @clearMode="never"
                @onChange={{this.updateLocale}}
                @value={{this.resolvedLocale}}
              />
            {{else}}
              <ComboBox
                class="locale-search"
                @content={{this.availableLocales}}
                @onChange={{this.updateLocale}}
                @options={{hash
                  filterable=true
                  headerAriaLabel=(i18n "admin.site_text.locale")
                }}
                @value={{this.resolvedLocale}}
                @valueProperty="value"
              />
            {{/if}}
          </div>
        </:inlineFilters>
        <:additionalFilters>
          <div class="filter-options">
            <label class="checkbox-label">
              <input
                checked={{this.resolvedOverridden}}
                id="toggle-overridden"
                type="checkbox"
                {{on "click" this.toggleOverridden}}
              />
              {{i18n "admin.site_text.show_overriden"}}
            </label>

            <label class="checkbox-label">
              <input
                checked={{this.resolvedOutdated}}
                id="toggle-outdated"
                type="checkbox"
                {{on "click" this.toggleOutdated}}
              />
              {{i18n "admin.site_text.show_outdated"}}
            </label>

            <label class="checkbox-label">
              <input
                checked={{this.resolvedOnlySelectedLocale}}
                id="toggle-only-locale"
                type="checkbox"
                {{on "click" this.toggleOnlySelectedLocale}}
              />
              {{i18n "admin.site_text.only_show_selected_locale"}}
            </label>

            {{#if this.showUntranslated}}
              <label class="checkbox-label">
                <input
                  checked={{this.resolvedUntranslated}}
                  id="toggle-untranslated"
                  type="checkbox"
                  {{on "click" this.toggleUntranslated}}
                />
                {{i18n "admin.site_text.show_untranslated"}}
              </label>
            {{/if}}
          </div>
          <DButton
            class="btn-flat site-texts__reset-filters"
            @action={{this.resetFilters}}
            @disabled={{not this.hasActiveFilters}}
            @label="filter_controls.reset"
          />
          <div class="site-texts__theme">
            <label id="site-text-theme-label">
              {{~i18n "admin.site_text.theme"~}}
            </label>
            {{! TODO (select-kit-replacement-cleanup): Remove the legacy branch after rollout. }}
            {{#if this.siteSettings.enable_new_select_controls}}
              <DSelect
                class="theme-search"
                @ariaLabelledBy="site-text-theme-label"
                @noneOption={{true}}
                @onChange={{this.updateTheme}}
                @options={{this.themeOptions}}
                @texts={{hash noneLabel=(i18n "admin.site_text.all_themes")}}
                @value={{this.themeId}}
              >
                <:option as |option|>
                  <span class="site-text-theme-option">
                    <span class="site-text-theme-option__name">
                      {{~option.record.name~}}
                    </span>
                    {{#if option.value}}
                      {{#if (eq option.record.enabled false)}}
                        <span class="site-text-theme-option__disabled">
                          {{i18n "admin.site_text.theme_disabled"}}
                        </span>
                      {{/if}}
                      <span
                        aria-hidden="true"
                        class="site-text-theme-option__id"
                      >
                        {{~concat "#" option.value~}}
                      </span>
                      <span class="sr-only">
                        {{i18n "admin.site_text.theme_id" id=option.value}}
                      </span>
                    {{/if}}
                  </span>
                </:option>
              </DSelect>
            {{else}}
              <SiteTextThemeSelector
                class="theme-search"
                @content={{this.availableThemes}}
                @onChange={{this.updateTheme}}
                @options={{hash
                  filterable=true
                  castInteger=true
                  clearable=true
                  none="admin.site_text.all_themes"
                  headerAriaLabel=(i18n "admin.site_text.theme")
                }}
                @value={{this.themeId}}
              />
            {{/if}}
          </div>
        </:additionalFilters>
      </DFilterControls>
    </div>

    {{#if this.extras.recommended}}
      <p class="site-texts__recommended">{{i18n
          "admin.site_text.recommended"
        }}</p>
    {{/if}}

    <DLoadMore
      class="site-text-list"
      @action={{this.loadMore}}
      @enabled={{this.canLoadMore}}
      @isLoading={{this.searching}}
    >
      {{#each this.siteTexts as |siteText|}}
        <SiteTextSummary
          @editAction={{this.edit}}
          @searchRegex={{this.extras.regex}}
          @siteText={{siteText}}
          @term={{this.q}}
        />
      {{else}}
        {{#unless this.searching}}
          {{i18n "admin.site_text.no_results"}}
        {{/unless}}
      {{/each}}
      <DConditionalLoadingSpinner @condition={{this.searching}} />
    </DLoadMore>
  </template>
}
