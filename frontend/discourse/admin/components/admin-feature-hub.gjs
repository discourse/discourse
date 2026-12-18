import Component from "@glimmer/component";
import { cached, tracked } from "@glimmer/tracking";
import { service } from "@ember/service";
import AdminFeatureSectionGrid from "discourse/admin/components/admin-feature-section-grid";
import { featureSettingNames } from "discourse/admin/lib/admin-ia-registry";
import { toggleSettingFor } from "discourse/admin/lib/admin-ia-toggles";
import DSegmentedControl from "discourse/components/d-segmented-control";
import DFilterInput from "discourse/ui-kit/d-filter-input";
import { i18n } from "discourse-i18n";

const MAX_MATCHES = 3;
const STATUSES = ["all", "on", "off"];

const spaced = (name) => name.replaceAll("_", " ");

// Spike: a hub's features, narrowed by a filter (names, descriptions and the
// settings placed on each feature) and by whether they are on.
export default class AdminFeatureHub extends Component {
  @service adminFeatureSettings;
  @service adminFeatureToggles;
  @service currentUser;

  @tracked filter = "";
  @tracked status = "all";

  updateFilter = (event) => {
    this.filter = event.target.value;
  };

  clearFilter = () => {
    this.filter = "";
  };

  selectStatus = (status) => {
    this.status = status;
  };

  // The settings a card matched through, when it matched through nothing else.
  matchesFor = (item) => {
    const matching = this.shown.find(
      (feature) => feature.item === item
    )?.matching;
    if (!matching) {
      return;
    }
    return {
      names: matching.slice(0, MAX_MATCHES).map(({ label }) => label),
      more: Math.max(matching.length - MAX_MATCHES, 0),
    };
  };

  constructor() {
    super(...arguments);
    if (this.currentUser?.admin) {
      this.adminFeatureToggles.load();
      this.adminFeatureSettings.load(this.settingNames, { refresh: true });
    }
  }

  // Moderators can't read site settings, so theirs is a filter of features.
  @cached
  get features() {
    const withSettings = this.currentUser?.admin;
    return this.args.section.items.map((item) => ({
      item,
      text: `${item.name} ${item.description ?? ""}`.toLowerCase(),
      settings: withSettings && !item.shortcut ? featureSettingNames(item) : [],
    }));
  }

  get settingNames() {
    return [...new Set(this.features.flatMap(({ settings }) => settings))];
  }

  get term() {
    return this.filter.trim().toLowerCase();
  }

  @cached
  get shown() {
    const { term, status } = this;
    return this.features
      .filter(
        ({ item }) => status === "all" || this.#isOn(item) === (status === "on")
      )
      .map((feature) => {
        if (!term || feature.text.includes(term)) {
          return feature;
        }
        const matching = this.#siteSettings(feature.settings)
          .map((name) => this.#settingLabel(name))
          .filter(
            ({ name, label }) =>
              name.includes(term) ||
              spaced(name).includes(term) ||
              label.toLowerCase().includes(term)
          );
        return matching.length ? { ...feature, matching } : null;
      })
      .filter(Boolean);
  }

  get items() {
    return this.shown.map(({ item }) => item);
  }

  get narrowed() {
    return this.shown.length < this.features.length;
  }

  get statuses() {
    return STATUSES.map((value) => ({
      value,
      label: i18n(`admin.new_navigation.hub.status_${value}`),
    }));
  }

  get placeholder() {
    const features = i18n("admin.new_navigation.hub.features", {
      count: this.features.length,
    });
    const count = this.adminFeatureSettings.count(this.settingNames);
    if (!count) {
      return i18n("admin.new_navigation.hub.filter_placeholder_features", {
        features,
      });
    }
    return i18n("admin.new_navigation.hub.filter_placeholder", {
      features,
      settings: i18n("admin.new_navigation.hub.settings", { count }),
    });
  }

  // A feature without a switch can't be off.
  #isOn(item) {
    const setting = item.shortcut ? null : toggleSettingFor(item.id);
    return setting && this.adminFeatureToggles.has(setting)
      ? this.adminFeatureToggles.isOn(setting)
      : true;
  }

  // The settings this site has, once the server has said which those are.
  #siteSettings(names) {
    return this.adminFeatureSettings.isLoaded(names)
      ? this.adminFeatureSettings.find(names).map(({ setting }) => setting)
      : names;
  }

  #settingLabel(name) {
    const label =
      this.adminFeatureSettings.get(name)?.humanized_name ?? spaced(name);
    return { name, label };
  }

  <template>
    <div class="admin-feature-hub" data-section-id={{@section.id}}>
      <div class="admin-feature-hub__controls">
        <DFilterInput
          class="admin-feature-hub__filter"
          placeholder={{this.placeholder}}
          @filterAction={{this.updateFilter}}
          @icons={{hash left="magnifying-glass"}}
          @onClearInput={{this.clearFilter}}
          @value={{this.filter}}
        />
        {{#if this.currentUser.admin}}
          <DSegmentedControl
            class="admin-feature-hub__status"
            @items={{this.statuses}}
            @name="admin-feature-hub-status"
            @onSelect={{this.selectStatus}}
            @size="small"
            @translatedLabel={{i18n "admin.new_navigation.hub.status_label"}}
            @value={{this.status}}
          />
        {{/if}}
        {{#if this.narrowed}}
          <span class="admin-feature-hub__count">
            {{i18n
              "admin.new_navigation.hub.showing"
              count=this.features.length
              shown=this.shown.length
            }}
          </span>
        {{/if}}
      </div>

      {{#if this.shown.length}}
        <AdminFeatureSectionGrid
          @items={{this.items}}
          @matchesFor={{this.matchesFor}}
          @sectionId={{@section.id}}
        />
      {{else}}
        <p class="admin-features__empty">{{i18n
            "admin.new_navigation.features.no_results"
          }}</p>
      {{/if}}
    </div>
  </template>
}
