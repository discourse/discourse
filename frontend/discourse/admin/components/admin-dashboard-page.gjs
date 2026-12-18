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
import { autoTrackedArray } from "discourse/lib/tracked-tools";

/**
 * @typedef {Object} LoadedDashboardSections
 * @property {string} [period]
 * @property {Date} [startDate]
 * @property {Date} [endDate]
 * @property {{ id: string, data?: unknown, error?: boolean }[]} sections
 * @property {{ sections: { id: string, visible: boolean }[] }} [configuration]
 */

/**
 * The dashboard with its data: sections, problems and the section
 * configuration. The date range lives in the caller's query params (`range`,
 * `start_date`, `end_date`), so today's /admin route and the Analytics ›
 * Dashboard feature tab share it.
 *
 * @param {string} [range]
 * @param {string} [startDate] YYYY-MM-DD, for a custom range
 * @param {string} [endDate] YYYY-MM-DD, for a custom range
 * @param {(params: object) => void} onChangeQueryParams
 * @param {boolean} [embedded] in a feature tab: no page header of its own
 */
export default class AdminDashboardPage extends Component {
  @service loadingSlider;

  /** @type {LoadedDashboardSections | null} */
  @tracked loadedSections = null;
  @tracked loadingSections = false;
  @tracked sectionsFetchError = false;
  @autoTrackedArray problems;

  _sectionsLoadId = 0;
  _sectionsLoadingCount = 0;
  _configSaveId = 0;
  _sectionDataCache = new Map();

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
    this.fetchSections();
  }

  @action
  setCustomDateRange(startDate, endDate) {
    this.args.onChangeQueryParams({
      range: PERIOD_CUSTOM,
      start_date: moment(startDate).format("YYYY-MM-DD"),
      end_date: moment(endDate).format("YYYY-MM-DD"),
    });
    this.fetchSections();
  }

  @action
  toggleSection(id) {
    const previous = this.loadedSections;
    const current = previous?.configuration?.sections ?? [];
    const wasVisible = current.find((s) => s.id === id)?.visible;
    const nextConfig = current.map((s) =>
      s.id === id ? { ...s, visible: !s.visible } : s
    );

    this.#applyConfigOptimistically(nextConfig);

    const needsRefetch = !wasVisible && !this._sectionDataCache.has(id);
    this.#persistConfiguration(nextConfig, previous, { needsRefetch });
  }

  @action
  reorderSections(fromIndex, toIndex) {
    const previous = this.loadedSections;
    const nextConfig = [...(previous?.configuration?.sections ?? [])];
    const [moved] = nextConfig.splice(fromIndex, 1);
    nextConfig.splice(toIndex, 0, moved);

    this.#applyConfigOptimistically(nextConfig);
    this.#persistConfiguration(nextConfig, previous, { needsRefetch: false });
  }

  @action
  async fetchSections() {
    const id = ++this._sectionsLoadId;
    const period = this.safePeriod;
    const startDate = this.startDate;
    const endDate = this.endDate;

    this.loadingSections = true;
    this.sectionsFetchError = false;

    this._sectionsLoadingCount += 1;
    if (this._sectionsLoadingCount === 1) {
      this.loadingSlider.transitionStarted({ showFallbackSpinner: false });
    }

    try {
      const model = await AdminDashboard.fetch({ startDate, endDate });

      if (id !== this._sectionsLoadId || this.isDestroying) {
        return;
      }

      this.loadedSections = {
        period,
        startDate,
        endDate,
        sections: model.sections,
        configuration: model.configuration,
      };
      this.problems = model.problems;
    } catch {
      if (id !== this._sectionsLoadId || this.isDestroying) {
        return;
      }
      this.sectionsFetchError = true;
    } finally {
      this._sectionsLoadingCount = Math.max(this._sectionsLoadingCount - 1, 0);
      if (this._sectionsLoadingCount === 0) {
        this.loadingSlider.transitionEnded();
      }

      if (id === this._sectionsLoadId && !this.isDestroying) {
        this.loadingSections = false;
      }
    }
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

  #customDate(value, edge) {
    if (this.safePeriod !== PERIOD_CUSTOM || !value) {
      return null;
    }
    const parsed = moment(value, "YYYY-MM-DD", true);
    return parsed.isValid() ? parsed[edge]("day").toDate() : null;
  }

  #applyConfigOptimistically(nextConfig) {
    for (const section of this.loadedSections?.sections ?? []) {
      this._sectionDataCache.set(section.id, section.data);
    }

    this.loadedSections = {
      ...this.loadedSections,
      sections: nextConfig
        .filter((s) => s.visible && this._sectionDataCache.has(s.id))
        .map((s) => ({ id: s.id, data: this._sectionDataCache.get(s.id) })),
      configuration: { sections: nextConfig },
    };
  }

  async #persistConfiguration(sections, revertTo, { needsRefetch } = {}) {
    const saveId = ++this._configSaveId;

    try {
      await ajax("/admin/dashboard/configuration.json", {
        type: "PUT",
        contentType: "application/json",
        data: JSON.stringify({ sections }),
      });

      if (needsRefetch && saveId === this._configSaveId) {
        await this.fetchSections();
      }
    } catch (e) {
      if (saveId === this._configSaveId) {
        this.loadedSections = revertTo;
      }
      popupAjaxError(e);
    }
  }

  <template>
    <RedesignedAdminDashboard
      @embedded={{@embedded}}
      @loadedSections={{this.loadedSections}}
      @loadingSections={{this.loadingSections}}
      @onIgnoreProblem={{this.ignoreProblem}}
      @onRefreshProblems={{this.refreshSiteAdvice}}
      @problems={{this.problems}}
      @refreshSections={{this.fetchSections}}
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
