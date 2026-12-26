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
  @tracked loaded = false;

  #loading;

  // Once per visit to the site; after a failure the next call asks again.
  load() {
    this.#loading ??= this.#fetch().catch((error) => {
      this.#loading = null;
      throw error;
    });
    return this.#loading;
  }

  async record({ url, title, icon }) {
    try {
      await this.load();
    } catch {
      // The visit still counts.
    }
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

  async #fetch() {
    const [{ visits }, { canOpenAdminPage }] = await Promise.all([
      ajax(URL),
      // the admin bundle keeps which pages moderators can open
      loadAdminModule("lib/admin-ia-moderation"),
    ]);
    this.visits = visits
      .filter((visit) => canOpenAdminPage(visit.url, this.currentUser))
      .map((visit) => ({ ...visit, at: Date.parse(visit.at) }));
    this.loaded = true;
  }
}
