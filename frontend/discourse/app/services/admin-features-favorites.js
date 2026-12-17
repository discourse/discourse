import { tracked } from "@glimmer/tracking";
import Service from "@ember/service";
import { ajax } from "discourse/lib/ajax";
import { popupAjaxError } from "discourse/lib/ajax-error";

const URL = "/admin/features/favorites.json";

// Spike: the admin pages this admin starred, stored per admin on the server.
export default class AdminFeaturesFavorites extends Service {
  @tracked pages = [];

  #loading;

  load() {
    this.#loading ??= ajax(URL)
      .then((result) => (this.pages = result.pages))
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

  async #save(pages, options) {
    const previous = this.pages;
    this.pages = pages;
    try {
      this.pages = (await ajax(URL, options)).pages;
    } catch (error) {
      this.pages = previous;
      popupAjaxError(error);
    }
  }
}
