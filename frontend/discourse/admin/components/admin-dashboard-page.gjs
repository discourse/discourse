import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { schedule } from "@ember/runloop";
import { service } from "@ember/service";
import RedesignedAdminDashboard from "discourse/admin/components/redesigned-admin-dashboard";
import {
  calculatePresetStartDate,
  DEFAULT_PERIOD,
  PERIOD_CUSTOM,
  VALID_PERIODS,
} from "discourse/admin/lib/dashboard-date-range";
import AdminDashboard from "discourse/admin/models/admin-dashboard";
import { ajax } from "discourse/lib/ajax";
import { popupAjaxError } from "discourse/lib/ajax-error";
import PreloadStore from "discourse/lib/preload-store";
import { autoTrackedArray } from "discourse/lib/tracked-tools";

/**
 * @typedef {Object} DashboardSectionState
 * @property {string} id
 * @property {unknown} [data]
 * @property {boolean} loaded
 * @property {boolean} loading
 * @property {boolean} stale
 * @property {boolean} error
 * @property {boolean} [configurationPending]
 * @property {string} [period]
 * @property {Date} [startDate]
 * @property {Date} [endDate]
 */

/**
 * @typedef {Object} LoadedDashboardSections
 * @property {string} [period]
 * @property {Date} [startDate]
 * @property {Date} [endDate]
 * @property {DashboardSectionState[]} sections
 * @property {AdminDashboard["layout"]} [layout]
 * @property {{ sections: { id: string, visible: boolean }[] }} [configuration]
 */

/**
 * The dashboard and its data. The date range comes from the caller's query
 * params (`@range`, `@startDate`, `@endDate`), and changes to it go back
 * through `@onChangeQueryParams`. `@embedded`: in a feature tab, which has
 * the page header, so the date range and Configure sit above the sections.
 */
export default class AdminDashboardPage extends Component {
  @service loadingSlider;

  /** @type {LoadedDashboardSections | null} */
  @tracked loadedSections = null;
  @tracked loadingSections = false;
  @tracked sectionsFetchError = false;
  @autoTrackedArray problems;

  #metadataLoadingCount = 0;
  #sectionsLoadId = 0;
  #pendingSave = null;
  #savedConfiguration;
  #sectionRequests = new Map();

  constructor() {
    super(...arguments);
    // After render: loading starts the page's loading slider, which the
    // render has already read.
    schedule("afterRender", this, this.fetchSections);
  }

  get safePeriod() {
    const { range, startDate, endDate } = this.args;
    if (!VALID_PERIODS.includes(range)) {
      return DEFAULT_PERIOD;
    }
    if (range === PERIOD_CUSTOM && (!startDate || !endDate)) {
      return DEFAULT_PERIOD;
    }
    return range;
  }

  get startDate() {
    return (
      this.#customDate(this.args.startDate, "startOf") ??
      calculatePresetStartDate(this.safePeriod)
    );
  }

  get endDate() {
    return (
      this.#customDate(this.args.endDate, "endOf") ??
      moment().endOf("day").toDate()
    );
  }

  @action
  setPeriod(period) {
    this.args.onChangeQueryParams({
      range: period,
      start_date: null,
      end_date: null,
    });
    this.#refreshSectionsForDateRange();
  }

  @action
  setCustomDateRange(startDate, endDate) {
    this.args.onChangeQueryParams({
      range: PERIOD_CUSTOM,
      start_date: moment(startDate).format("YYYY-MM-DD"),
      end_date: moment(endDate).format("YYYY-MM-DD"),
    });
    this.#refreshSectionsForDateRange();
  }

  @action
  toggleSection(id) {
    const previous = this.loadedSections;
    const current = previous?.configuration?.sections ?? [];
    const wasVisible = current.find((section) => section.id === id)?.visible;
    const nextConfig = current.map((s) =>
      s.id === id ? { ...s, visible: !s.visible } : s
    );

    this.#applyConfigOptimistically(nextConfig);
    if (wasVisible === false) {
      this.#updateSection(id, { configurationPending: true });
    }
    this.#queueConfiguration(nextConfig, previous.configuration);
  }

  @action
  reorderSections(fromIndex, toIndex) {
    const previous = this.loadedSections;
    const nextConfig = [...(previous?.configuration?.sections ?? [])];
    const [moved] = nextConfig.splice(fromIndex, 1);
    nextConfig.splice(toIndex, 0, moved);

    this.#applyConfigOptimistically(nextConfig);
    this.#queueConfiguration(nextConfig, previous.configuration);
  }

  @action
  async fetchSections() {
    const id = ++this.#sectionsLoadId;
    this.loadingSections = true;
    this.sectionsFetchError = false;
    this.#markSectionsStaleForDateRange();

    const preloaded = PreloadStore.get("adminDashboard");
    if (preloaded) {
      PreloadStore.remove("adminDashboard");
    } else {
      this.#startMetadataLoading();
    }

    try {
      if (this.#pendingSave) {
        await this.#pendingSave;
      }
      const model = preloaded ?? (await AdminDashboard.fetch());

      if (id !== this.#sectionsLoadId || this.isDestroying) {
        return;
      }

      const sectionsById = new Map(
        this.loadedSections?.sections.map((section) => [section.id, section])
      );
      const configurationSectionIds = model.configuration?.sections.map(
        (section) => section.id
      );
      const sectionIds =
        configurationSectionIds ?? model.sections.map((section) => section.id);

      this.loadedSections = {
        period: this.safePeriod,
        startDate: this.startDate,
        endDate: this.endDate,
        sections: sectionIds.map(
          (sectionId) =>
            sectionsById.get(sectionId) ?? this.#newSection(sectionId)
        ),
        layout: model.layout,
        configuration: model.configuration,
      };
      this.problems = model.problems;
    } catch {
      if (id !== this.#sectionsLoadId || this.isDestroying) {
        return;
      }
      this.sectionsFetchError = true;
    } finally {
      if (!preloaded) {
        this.#finishMetadataLoading();
      }

      if (id === this.#sectionsLoadId && !this.isDestroying) {
        this.loadingSections = false;
      }
    }
  }

  @action
  async loadSection(sectionId, intersection) {
    if (intersection && !intersection.isIntersecting) {
      return;
    }

    const section = this.loadedSections?.sections.find(
      (candidate) => candidate.id === sectionId
    );
    if (
      !section ||
      this.loadingSections ||
      (intersection && section.error) ||
      this.loadedSections.configuration?.sections.some(
        (item) => item.id === sectionId && !item.visible
      ) ||
      section.configurationPending ||
      section.loading ||
      (section.loaded && !section.stale)
    ) {
      return;
    }

    const { period, startDate, endDate } = this.loadedSections;
    const request = AdminDashboard.fetchSection(sectionId, {
      startDate,
      endDate,
    });
    this.#sectionRequests.set(sectionId, request);
    this.#updateSection(sectionId, { loading: true, error: false });

    try {
      const { data } = await request;
      if (request === this.#sectionRequests.get(sectionId)) {
        this.#updateSection(sectionId, {
          data,
          loaded: true,
          loading: false,
          stale: false,
          period,
          startDate,
          endDate,
        });
      }
    } catch {
      if (request === this.#sectionRequests.get(sectionId)) {
        this.#updateSection(sectionId, { loading: false, error: true });
      }
    }
  }

  @action
  async refreshSection(sectionId) {
    this.#updateSection(sectionId, {
      loading: false,
      error: false,
      stale: true,
    });
    await this.loadSection(sectionId);
  }

  @action
  async refreshSiteAdvice() {
    try {
      const model = await AdminDashboard.fetchProblems();
      this.problems = model.problems;
    } catch (error) {
      popupAjaxError(error);
    }
  }

  @action
  async ignoreProblem(problem) {
    try {
      await ajax(`/admin/admin_notices/${problem.id}`, { type: "DELETE" });
      this.problems = this.problems.filter(
        (candidate) => candidate.id !== problem.id
      );
    } catch (error) {
      popupAjaxError(error);
    }
  }

  #refreshSectionsForDateRange() {
    if (this.loadingSections) {
      return;
    }
    if (!this.loadedSections || this.sectionsFetchError) {
      this.fetchSections();
      return;
    }

    this.#markSectionsStaleForDateRange();
  }

  #markSectionsStaleForDateRange() {
    this.#sectionRequests.clear();
    if (!this.loadedSections) {
      return;
    }

    this.loadedSections = {
      ...this.loadedSections,
      period: this.safePeriod,
      startDate: this.startDate,
      endDate: this.endDate,
      sections: this.loadedSections.sections.map((section) => ({
        ...section,
        loading: false,
        error: false,
        stale: section.loaded,
      })),
    };
  }

  #startMetadataLoading() {
    this.#metadataLoadingCount += 1;
    if (this.#metadataLoadingCount === 1) {
      this.loadingSlider.transitionStarted({ showFallbackSpinner: false });
    }
  }

  #finishMetadataLoading() {
    this.#metadataLoadingCount = Math.max(this.#metadataLoadingCount - 1, 0);
    if (this.#metadataLoadingCount === 0) {
      this.loadingSlider.transitionEnded();
    }
  }

  #updateSection(sectionId, attributes) {
    this.loadedSections = {
      ...this.loadedSections,
      sections: this.loadedSections.sections.map((section) =>
        section.id === sectionId ? { ...section, ...attributes } : section
      ),
    };
  }

  #newSection(id) {
    return {
      id,
      data: null,
      loaded: false,
      loading: false,
      error: false,
      stale: false,
    };
  }

  #customDate(value, edge) {
    if (this.safePeriod !== PERIOD_CUSTOM || !value) {
      return null;
    }
    const parsed = moment(value, "YYYY-MM-DD", true);
    return parsed.isValid() ? parsed[edge]("day").toDate() : null;
  }

  #applyConfigOptimistically(nextConfig) {
    const sectionsById = new Map(
      this.loadedSections.sections.map((section) => [section.id, section])
    );

    this.loadedSections = {
      ...this.loadedSections,
      sections: nextConfig.map(
        ({ id }) => sectionsById.get(id) ?? this.#newSection(id)
      ),
      configuration: { sections: nextConfig },
    };
  }

  #queueConfiguration(sections, previous) {
    if (!this.#pendingSave) {
      this.#savedConfiguration = previous;
    }

    // Each PUT replaces the entire layout, so writes must arrive in order.
    const save = this.#persistConfiguration(sections, this.#pendingSave);
    this.#pendingSave = save;
  }

  async #persistConfiguration(sections, pending) {
    if (pending) {
      await pending;
    }
    try {
      await ajax("/admin/dashboard/configuration.json", {
        type: "PUT",
        contentType: "application/json",
        data: JSON.stringify({ sections }),
      });
      this.#savedConfiguration = { sections };
    } catch (e) {
      popupAjaxError(e);
    } finally {
      if (this.loadedSections.configuration.sections === sections) {
        this.#pendingSave = null;
        this.loadedSections = {
          ...this.loadedSections,
          configuration: this.#savedConfiguration,
          sections: this.loadedSections.sections.map((section) =>
            section.configurationPending
              ? { ...section, configurationPending: false }
              : section
          ),
        };
      }
    }
  }

  <template>
    <RedesignedAdminDashboard
      @embedded={{@embedded}}
      @loadedSections={{this.loadedSections}}
      @loadingSections={{this.loadingSections}}
      @loadSection={{this.loadSection}}
      @onIgnoreProblem={{this.ignoreProblem}}
      @onRefreshProblems={{this.refreshSiteAdvice}}
      @problems={{this.problems}}
      @refreshSection={{this.refreshSection}}
      @reorderSections={{this.reorderSections}}
      @requestedEndDate={{this.endDate}}
      @requestedPeriod={{this.safePeriod}}
      @requestedStartDate={{this.startDate}}
      @sectionsFetchError={{this.sectionsFetchError}}
      @setCustomDateRange={{this.setCustomDateRange}}
      @setPeriod={{this.setPeriod}}
      @toggleSection={{this.toggleSection}}
    />
  </template>
}
