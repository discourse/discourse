import Service, { service } from "discourse/lib/service";
import { isEmpty } from "@ember/utils";
import { ajax } from "discourse/lib/ajax";
import { popupAjaxError } from "discourse/lib/ajax-error";
import { makeArray } from "discourse/lib/helpers";
import { cleanTagName, sortTagRows } from "discourse/lib/tag-name";
import { i18n } from "discourse-i18n";
import SiteSettingsService from "discourse/services/site-settings";
import SiteService from "discourse/services/site";

export default class TagUtils extends Service {
  @service(() => SiteSettingsService) siteSettings;
  @service(() => SiteService) site;

  searchTags(url, data, callback) {
    return ajax(url, { data })
      .then((json) => callback(json))
      .catch(popupAjaxError);
  }

  sortSearchResults(results, filter) {
    return sortTagRows(results, {
      alphabetical: this.siteSettings.tags_sort_alphabetically,
      exact: filter && cleanTagName(filter, this.siteSettings),
    });
  }

  validateCreate(
    filter,
    content,
    maximum,
    addError,
    termMatchesForbidden,
    getValue,
    value
  ) {
    if (!filter.length) {
      return;
    }

    if (maximum && makeArray(value).length >= parseInt(maximum, 10)) {
      addError(
        i18n("select_kit.max_content_reached", {
          count: parseInt(maximum, 10),
        })
      );
      return false;
    }

    const filterRegexp = new RegExp(this.site.tags_filter_regexp, "g");
    filter = filter.replace(filterRegexp, "").trim().toLowerCase();

    if (termMatchesForbidden) {
      return false;
    }

    const toLowerCaseOrUndefined = (string) => {
      if (isEmpty(string)) {
        return undefined;
      }
      return typeof string === "string" ? string.toLowerCase() : undefined;
    };

    const inCollection = content
      .map((c) => toLowerCaseOrUndefined(c?.name || getValue(c)))
      .filter(Boolean)
      .includes(filter);

    const inSelection = (value || [])
      .map((s) => toLowerCaseOrUndefined(s))
      .filter(Boolean)
      .includes(filter);

    if (inCollection || inSelection) {
      return false;
    }

    return true;
  }

  createContentFromInput(input) {
    return cleanTagName(input, this.siteSettings);
  }
}
