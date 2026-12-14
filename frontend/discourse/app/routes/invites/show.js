import { service } from "discourse/lib/service";
import { ajax } from "discourse/lib/ajax";
import { deepMerge } from "discourse/lib/object";
import PreloadStore from "discourse/lib/preload-store";
import DiscourseRoute from "discourse/routes/discourse";
import { i18n } from "discourse-i18n";
import SiteSettingsService from "discourse/services/site-settings";

export default class InvitesShow extends DiscourseRoute {
  @service(() => SiteSettingsService) siteSettings;

  titleToken() {
    return i18n("invites.accept_title");
  }

  model(params) {
    if (PreloadStore.get("invite_info")) {
      return PreloadStore.getAndRemove("invite_info").then((json) =>
        deepMerge(params, json)
      );
    } else {
      return ajax(`/invites/${params.token}`).then((json) =>
        deepMerge(params, json)
      );
    }
  }

  activate() {
    super.activate(...arguments);

    if (this.siteSettings.login_required) {
      this.controllerFor("application").setProperties({
        showSiteHeader: false,
      });
    }
  }

  deactivate() {
    super.deactivate(...arguments);

    if (this.siteSettings.login_required) {
      this.controllerFor("application").setProperties({
        showSiteHeader: true,
      });
    }
  }

  setupController(controller, model) {
    super.setupController(...arguments);
    controller.accountUsername = model.username;
    controller.codeInviteStep = "email";

    if (model.user_fields) {
      controller.userFields.forEach((userField) => {
        const value = model.user_fields[userField.field.id];
        // Number fields can legitimately hold 0.
        if (value || value === 0) {
          userField.value = value;
        }
      });
    }
  }
}
