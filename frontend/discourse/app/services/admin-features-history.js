import { tracked } from "@glimmer/tracking";
import Service, { service } from "@ember/service";
import { ajax } from "discourse/lib/ajax";
import { popupAjaxError } from "discourse/lib/ajax-error";
import loadAdminModule from "discourse/lib/load-admin-module";

const URL = "/admin/features/history.json";
const MAX_VISITS = 500;

// The admin pages this staff member visited, for the new admin navigation.
// The server keeps 30 days, up to 500 visits.
export default class AdminFeaturesHistory extends Service {
  @service currentUser;

  @tracked visits = [];

  #loading;

  load() {
    this.#loading ??= Promise.all([
      ajax(URL),
      // the admin bundle keeps which pages moderators can open
      loadAdminModule("lib/admin-ia-moderation"),
    ])
      .then(
        ([result, { canOpenAdminPage }]) =>
          (this.visits = result.visits
            .filter((visit) => canOpenAdminPage(visit.url, this.currentUser))
            .map((visit) => ({ ...visit, at: Date.parse(visit.at) })))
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
