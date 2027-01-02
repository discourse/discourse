import { cached, tracked } from "@glimmer/tracking";
import Service, { service } from "@ember/service";
import {
  historyPageForRoute,
  historyPageTitles,
} from "discourse/admin/lib/admin-ia-page";
import { adminIaSections } from "discourse/admin/lib/admin-ia-registry";
import { canOpenAdminPage } from "discourse/lib/admin-ia-moderation";
import { ajax } from "discourse/lib/ajax";
import { popupAjaxError } from "discourse/lib/ajax-error";

const URL = "/admin/features/history.json";
const MAX_VISITS = 500;

// The first GET can already include some of this tab's optimistic visits.
function mergeVisits(saved, local) {
  for (
    let start = Math.max(0, saved.length - local.length);
    start < saved.length;
    start++
  ) {
    if (
      saved[start].url === local[0].url &&
      saved.slice(start).every((visit, index) => visit.url === local[index].url)
    ) {
      return [...saved.slice(0, start), ...local].slice(-MAX_VISITS);
    }
  }
  return [...saved, ...local].slice(-MAX_VISITS);
}

export default class AdminFeaturesHistory extends Service {
  @service currentUser;
  @service router;

  @tracked visits = [];
  @tracked loaded = false;

  #loading;

  @cached
  get _sections() {
    return adminIaSections();
  }

  @cached
  get _titles() {
    return historyPageTitles(this._sections);
  }

  // Once per visit to the site; after a failure the next call asks again.
  load() {
    this.#loading ??= this.#fetch().catch((error) => {
      this.#loading = null;
      throw error;
    });
    return this.#loading;
  }

  async record(routeInfo) {
    const url = this.router.currentURL;
    if (
      !this.currentUser?.staff ||
      routeInfo.name === "adminHistory" ||
      this.visits.at(-1)?.url === url
    ) {
      return;
    }
    const page = historyPageForRoute(routeInfo, this._sections);
    if (!page) {
      return;
    }

    const { i18nKey, icon } = page;
    const formatTitle = this._titles.get(i18nKey);
    if (!formatTitle) {
      return;
    }
    const visit = { url, title: formatTitle(), icon, at: Date.now() };
    this.visits = [...this.visits, visit].slice(-MAX_VISITS);
    if (!page.dynamicTitle) {
      return { i18nKey };
    }

    // A report title can arrive after another navigation or Clear.
    const dynamicTitle = await page.dynamicTitle;
    const index = this.visits.indexOf(visit);
    if (index === -1) {
      return;
    }
    if (dynamicTitle) {
      this.visits = this.visits.with(index, {
        ...visit,
        title: formatTitle(dynamicTitle),
      });
    }
    return { i18nKey, dynamicTitle };
  }

  async clear() {
    const previous = this.visits;
    this.visits = [];
    try {
      await ajax(URL, { type: "DELETE" });
    } catch (error) {
      this.visits = previous;
      popupAjaxError(error);
    }
  }

  async #fetch() {
    const { visits } = await ajax(URL);
    const titles = this._titles;
    const saved = visits
      .filter(
        (visit) =>
          titles.has(visit.i18n_key) &&
          canOpenAdminPage(visit.url, this.currentUser)
      )
      .map(({ url, i18n_key, dynamic_title, icon, at }) => ({
        url,
        title: titles.get(i18n_key)(dynamic_title),
        icon,
        at: Date.parse(at),
      }));
    this.visits = mergeVisits(saved, this.visits);
    this.loaded = true;
  }
}
