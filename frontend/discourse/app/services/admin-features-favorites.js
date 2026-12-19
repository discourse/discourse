import { tracked } from "@glimmer/tracking";
import Service, { service } from "@ember/service";
import { ajax } from "discourse/lib/ajax";
import { popupAjaxError } from "discourse/lib/ajax-error";
import loadAdminModule from "discourse/lib/load-admin-module";

const URL = "/admin/features/favorites.json";

// The admin pages this staff member starred in the new admin navigation,
// stored per user on the server.
export default class AdminFeaturesFavorites extends Service {
  @service currentUser;

  @tracked pages = [];

  #loading;

  load() {
    this.#loading ??= ajax(URL)
      .then(async (result) => (this.pages = await this.#openable(result.pages)))
      .catch((error) => {
        this.#loading = null;
        popupAjaxError(error);
      });
    return this.#loading;
  }

  has(url) {
    return this.pages.some((page) => page.url === url);
  }

  toggle(page) {
    return this.has(page.url) ? this.remove(page.url) : this.add(page);
  }

  add({ url, title, icon }) {
    if (this.has(url)) {
      return;
    }
    return this.#save([...this.pages, { url, title, icon }], {
      type: "POST",
      data: { url, title, icon },
    });
  }

  remove(url) {
    return this.#save(
      this.pages.filter((page) => page.url !== url),
      { type: "DELETE", data: { url } }
    );
  }

  reorder(urls) {
    const byUrl = new Map(this.pages.map((page) => [page.url, page]));
    return this.#save(urls.map((url) => byUrl.get(url)).filter(Boolean), {
      type: "PUT",
      data: { urls },
    });
  }

  // the admin bundle keeps which pages moderators can open
  async #openable(pages) {
    const { canOpenAdminPage } = await loadAdminModule(
      "lib/admin-ia-moderation"
    );
    return pages.filter((page) => canOpenAdminPage(page.url, this.currentUser));
  }

  async #save(pages, options) {
    const previous = this.pages;
    this.pages = pages;
    try {
      this.pages = await this.#openable((await ajax(URL, options)).pages);
    } catch (error) {
      this.pages = previous;
      popupAjaxError(error);
    }
  }
}
