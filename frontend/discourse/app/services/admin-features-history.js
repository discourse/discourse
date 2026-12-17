import { tracked } from "@glimmer/tracking";
import Service from "@ember/service";
import { ajax } from "discourse/lib/ajax";
import { popupAjaxError } from "discourse/lib/ajax-error";

const URL = "/admin/features/history.json";
const MAX_VISITS = 500;

// Spike: the admin pages this admin visited, stored per admin on the server
// (which keeps 30 days, up to 500 visits).
export default class AdminFeaturesHistory extends Service {
  @tracked visits = [];

  #loading;

  load() {
    this.#loading ??= ajax(URL)
      .then(
        (result) =>
          (this.visits = result.visits.map((visit) => ({
            ...visit,
            at: Date.parse(visit.at),
          })))
      )
      .catch(() => (this.#loading = null));
    return this.#loading;
  }

  async record({ url, title, icon }) {
    await this.load();
    if (this.visits.at(-1)?.url === url) {
      return;
    }
    const previous = this.visits;
    this.visits = [...previous, { url, title, icon, at: Date.now() }].slice(
      -MAX_VISITS
    );
    try {
      await ajax(URL, { type: "POST", data: { url, title, icon } });
    } catch {
      this.visits = previous;
    }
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
}
