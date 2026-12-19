import { tracked } from "@glimmer/tracking";
import Service, { service } from "@ember/service";
import { canOpenAdminPage } from "discourse/lib/admin-ia-moderation";
import { ajax } from "discourse/lib/ajax";
import { popupAjaxError } from "discourse/lib/ajax-error";

const URL = "/admin/features/history.json";
const NOT_RECORDED = ["/admin/history"];
const MAX_VISITS = 500;

// Spike: the admin pages this staff member visited, stored per user on the
// server (which keeps 30 days, up to 500 visits).
export default class AdminFeaturesHistory extends Service {
  @service currentUser;

  @tracked visits = [];

  #loading;

  load() {
    this.#loading ??= ajax(URL)
      .then(
        (result) =>
          (this.visits = result.visits
            .filter((visit) => canOpenAdminPage(visit.url, this.currentUser))
            .map((visit) => ({ ...visit, at: Date.parse(visit.at) })))
      )
      .catch(() => (this.#loading = null));
    return this.#loading;
  }

  async record({ url, title, icon }) {
    await this.load();
    if (this.visits.at(-1)?.url === url || NOT_RECORDED.includes(url)) {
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
