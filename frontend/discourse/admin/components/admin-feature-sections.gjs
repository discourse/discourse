import Component from "@glimmer/component";
import { cached, tracked } from "@glimmer/tracking";
import { isDestroying } from "@ember/destroyable";
import { trackedMap } from "@ember/reactive/collections";
import { service } from "@ember/service";
import AdminFeatureToggle from "discourse/admin/components/admin-feature-toggle";
import AdminSiteSettingsChangesBanner from "discourse/admin/components/admin-site-settings-changes-banner";
import SiteSetting from "discourse/admin/components/site-setting";
import { featureSettingNames } from "discourse/admin/lib/admin-ia-registry";
import { toggleSettingFor } from "discourse/admin/lib/admin-ia-toggles";
import SiteSettingFilter from "discourse/admin/lib/site-setting-filter";
import DiscourseURL from "discourse/lib/url";
import DButton from "discourse/ui-kit/d-button";
import DConditionalLoadingSpinner from "discourse/ui-kit/d-conditional-loading-spinner";
import DFilterInput from "discourse/ui-kit/d-filter-input";
import dConcatClass from "discourse/ui-kit/helpers/d-concat-class";
import dObserveIntersection from "discourse/ui-kit/modifiers/d-observe-intersection";
import { i18n } from "discourse-i18n";

const FILTER_MIN_SETTINGS = 8;

// The band of the viewport a section has to reach to be the one "in view".
const IN_VIEW_MARGIN = "-15% 0px -75% 0px";

// Spike: a feature's settings on one page, in sections (one per former
// settings or editor tab). A filter and "Only show changed" narrow the rows.
export default class AdminFeatureSections extends Component {
  @service adminFeatureSettings;
  @service adminSiteSettingStore;

  @tracked filter = "";
  @tracked loading = true;
  @tracked onlyChanged = false;
  @tracked sectionInView = null;

  updateFilter = (event) => {
    this.filter = event.target.value;
    this.#applyFilter();
  };
  clearFilter = () => {
    this.filter = "";
    this.#applyFilter();
  };

  toggleOnlyChanged = (event) => {
    this.onlyChanged = event.target.checked;
    this.#applyFilter();
  };

  sectionSeen = (id, entry) => {
    if (entry.isIntersecting) {
      this.sectionInView = id;
    }
  };

  setOverridden = (id, overridden) => {
    this.#overridden.set(id, overridden);
  };

  #matched = tracked(null);

  #overridden = trackedMap();

  constructor() {
    super(...arguments);
    this.#load();
  }

  // Every section, with the settings this site has for its rows.
  @cached
  get all() {
    return this.args.sections.map((section) => ({
      ...section,
      settings: this.adminFeatureSettings.find(section.rows),
    }));
  }

  get term() {
    return this.filter.trim();
  }

  get isFiltering() {
    return this.term !== "" || this.onlyChanged;
  }

  // A section left without rows by the filter goes away. One that is not a
  // list of settings (an editor) stays.
  get sections() {
    const matched = this.#matched.value;
    return this.all
      .map((section) => ({
        ...section,
        overridden: this.#overridden.get(section.id),
        settings: section.settings.filter(
          (setting) =>
            (!matched || matched.has(setting.setting)) &&
            this.adminSiteSettingStore.isVisible(setting, this.term)
        ),
      }))
      .filter((section) => {
        const standalone = section.form || section.page;
        if (this.isFiltering) {
          return (
            section.settings.length || (standalone && !section.rows.length)
          );
        }
        return section.settings.length || standalone || section.toggleSetting;
      });
  }

  get rowCount() {
    return this.all.reduce((sum, { settings }) => sum + settings.length, 0);
  }

  get showFilter() {
    return this.rowCount >= FILTER_MIN_SETTINGS;
  }

  // A page with a switch says this in its status bar.
  get summary() {
    return this.rowCount && !toggleSettingFor(this.args.item.id)
      ? this.adminFeatureSettings.summary(featureSettingNames(this.args.item))
      : null;
  }

  // A page with more than one section names each and lists them beside it.
  get sectioned() {
    return this.all.length > 1;
  }

  // The settings decide which sections this site has, so the list waits.
  get showToc() {
    return this.sectioned && !this.loading;
  }

  get currentSection() {
    const { sections } = this;
    return sections.some(({ id }) => id === this.sectionInView)
      ? this.sectionInView
      : sections[0]?.id;
  }

  get noMatches() {
    return (
      this.isFiltering && !this.sections.some(({ settings }) => settings.length)
    );
  }

  get emptyMessage() {
    return this.term
      ? i18n("admin.new_navigation.page.no_match", { filter: this.term })
      : i18n("admin.new_navigation.page.none_changed");
  }

  get legacyCount() {
    return this.all.reduce((sum, { legacyCount }) => sum + legacyCount, 0);
  }

  async #load() {
    await this.adminFeatureSettings.load(
      this.args.sections.flatMap(({ rows }) => rows)
    );
    if (isDestroying(this)) {
      return;
    }
    this.loading = false;

    const anchor = window.location.hash.slice(1);
    if (this.args.sections.some(({ id }) => id === anchor)) {
      DiscourseURL.jumpToElement(anchor);
    }
  }

  // Matches are worked out when the controls change, not as settings do, so
  // a row doesn't vanish while it is being edited.
  #applyFilter() {
    if (!this.isFiltering) {
      this.#matched.value = null;
      return;
    }
    const groups = this.all.map(({ id, name, settings }) => ({
      nameKey: id,
      name,
      siteSettings: settings,
    }));
    const matches = new SiteSettingFilter(groups).filterSettings(this.term, {
      includeAllCategory: false,
      onlyOverridden: this.onlyChanged,
    });
    this.#matched.value = new Set(
      matches.flatMap(({ siteSettings }) =>
        siteSettings.map(({ setting }) => setting)
      )
    );
  }

  <template>
    <div class="admin-feature-sections" data-feature-id={{@item.id}}>
      <div
        class={{dConcatClass
          "admin-feature-sections__layout"
          (if this.sectioned "--with-toc")
        }}
      >
        <DConditionalLoadingSpinner
          class="admin-feature-sections__main"
          @condition={{this.loading}}
        >
          {{#if (or this.showFilter this.summary)}}
            <div class="admin-feature-filter">
              {{#if this.showFilter}}
                <DFilterInput
                  class="admin-feature-filter__input"
                  placeholder={{i18n
                    "admin.new_navigation.page.filter_placeholder"
                  }}
                  @filterAction={{this.updateFilter}}
                  @icons={{hash left="magnifying-glass"}}
                  @onClearInput={{this.clearFilter}}
                  @value={{this.filter}}
                />
                <label class="admin-feature-filter__changed">
                  <input
                    checked={{this.onlyChanged}}
                    type="checkbox"
                    {{on "change" this.toggleOnlyChanged}}
                  />
                  {{i18n "admin.new_navigation.page.only_changed"}}
                </label>
              {{/if}}
              {{#if this.summary}}
                <span class="admin-feature-filter__summary">
                  {{this.summary}}
                </span>
              {{/if}}
            </div>
          {{/if}}

          {{#if this.noMatches}}
            <p class="admin-feature-sections__empty">{{this.emptyMessage}}</p>
          {{/if}}

          {{#each this.sections key="id" as |part|}}
            <section
              class="admin-feature-section"
              data-section-id={{part.id}}
              id={{part.id}}
              {{dObserveIntersection
                (fn this.sectionSeen part.id)
                rootMargin=IN_VIEW_MARGIN
                threshold=0
              }}
            >
              {{#if (or this.sectioned part.toggleSetting)}}
                <header class="admin-feature-section__header">
                  <h2 class="admin-feature-section__title">{{part.name}}</h2>
                  {{#if part.count}}
                    <span class="admin-feature-section__count">{{i18n
                        "admin.new_navigation.card.settings"
                        count=part.count
                      }}</span>
                  {{/if}}
                  {{#if part.overridden}}
                    <span class="admin-feature-section__tag">{{i18n
                        "admin.new_navigation.page.overridden"
                      }}</span>
                  {{/if}}
                  <AdminFeatureToggle
                    @name={{part.name}}
                    @setting={{part.toggleSetting}}
                  />
                </header>
                {{#if part.description}}
                  <p
                    class="admin-feature-section__description"
                  >{{part.description}}</p>
                {{/if}}
              {{/if}}

              {{#if part.page}}
                <DButton
                  class="btn-default admin-feature-section__page"
                  @href={{part.tab.href}}
                  @icon="arrow-right"
                  @route={{part.tab.route}}
                  @routeModels={{part.tab.routeModels}}
                  @translatedLabel={{i18n
                    "admin.new_navigation.tab.manage"
                    name=part.name
                  }}
                />
              {{/if}}

              {{#if part.form}}
                <div class="admin-feature-section__form">
                  <part.form
                    @onChangeQueryParams={{@onChangeQueryParams}}
                    @onOverriddenChange={{fn this.setOverridden part.id}}
                    @queryParams={{@queryParams}}
                  />
                </div>
              {{/if}}

              {{#if part.settings.length}}
                <div
                  class="admin-feature-section__settings form-horizontal settings"
                >
                  {{#each part.settings key="setting" as |setting|}}
                    <SiteSetting @setting={{setting}} />
                  {{/each}}
                </div>
              {{/if}}
            </section>
          {{/each}}

          {{#if this.legacyCount}}
            <p class="admin-feature-sections__legacy">
              {{i18n
                "admin.new_navigation.tab.legacy_hidden"
                count=this.legacyCount
              }}
            </p>
          {{/if}}
        </DConditionalLoadingSpinner>

        {{#if this.showToc}}
          <nav
            aria-label={{i18n "admin.new_navigation.page.on_this_page"}}
            class="admin-feature-toc"
          >
            <h2 class="admin-feature-toc__title">{{i18n
                "admin.new_navigation.page.on_this_page"
              }}</h2>
            <ul class="admin-feature-toc__list">
              {{#each this.sections key="id" as |part|}}
                <li>
                  <a
                    aria-current={{if
                      (eq part.id this.currentSection)
                      "location"
                    }}
                    class={{dConcatClass
                      "admin-feature-toc__link"
                      (if (eq part.id this.currentSection) "--active")
                    }}
                    href="#{{part.id}}"
                  >{{part.name}}</a>
                </li>
              {{/each}}
            </ul>
          </nav>
        {{/if}}
      </div>
    </div>

    <AdminSiteSettingsChangesBanner />
  </template>
}
