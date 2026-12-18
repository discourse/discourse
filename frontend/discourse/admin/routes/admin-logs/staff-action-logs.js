import EmberObject from "@ember/object";
import FeatureTabRedirectRoute from "discourse/admin/lib/feature-tab-redirect-route";

// Opens Logs & screening › Staff actions. Links from user pages, settings
// and admin tools name this route with filters (an object): the query
// params stay declared so they serialize as today (JSON) on the way.
export default class AdminLogsStaffActionLogsRoute extends FeatureTabRedirectRoute {
  queryParams = {
    filters: { replace: true },
    startDate: { replace: true },
    endDate: { replace: true },
  };

  deserializeQueryParam(value, urlKey, defaultValueType) {
    if (urlKey === "filters" && value) {
      return EmberObject.create(JSON.parse(decodeURIComponent(value)));
    }
    if (urlKey === "startDate" || urlKey === "endDate") {
      return value ? moment(value) : null;
    }

    return super.deserializeQueryParam(value, urlKey, defaultValueType);
  }

  serializeQueryParam(value, urlKey, defaultValueType) {
    if (urlKey === "filters") {
      if (value && Object.keys(value).length > 0) {
        return JSON.stringify(value);
      } else {
        return null;
      }
    }
    if (urlKey === "startDate" || urlKey === "endDate") {
      return value ? value.toISOString() : null;
    }

    return super.serializeQueryParam(value, urlKey, defaultValueType);
  }
}
