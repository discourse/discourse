import { tracked } from "@glimmer/tracking";
import { ajax } from "discourse/lib/ajax";
import { isRateLimitError, popupAjaxError } from "discourse/lib/ajax-error";

export function sameCategoryIds(ids, otherIds) {
  return (
    ids.length === (otherIds?.length ?? 0) &&
    ids.every((id) => otherIds.includes(id))
  );
}

export default class DashboardFilterRequest {
  @tracked loading = false;
  @tracked rateLimited = false;
  @tracked response = null;

  #request;

  reset() {
    this.#request = null;
    this.loading = false;
    this.rateLimited = false;
    this.response = null;
  }

  async load(url, data) {
    const request = ajax(url, { data });
    this.#request = request;
    this.loading = true;
    try {
      const response = await request;
      if (request === this.#request) {
        this.response = response;
        this.rateLimited = false;
      }
    } catch (error) {
      if (request !== this.#request) {
        return;
      }
      if (isRateLimitError(error)) {
        this.rateLimited = true;
      } else {
        popupAjaxError(error);
      }
    } finally {
      if (request === this.#request) {
        this.loading = false;
      }
    }
  }
}
