import { tracked } from "@glimmer/tracking";
import Controller from "@ember/controller";
import { action } from "@ember/object";
import { getOwner } from "@ember/owner";
import { service } from "@ember/service";
import { trustHTML } from "@ember/template";
import curryComponent from "ember-curry-component";
import DismissNotificationConfirmationModal from "discourse/components/modal/dismiss-notification-confirmation";
import { ajax } from "discourse/lib/ajax";
import { cappedCountText } from "discourse/lib/capped-count";
import getURL from "discourse/lib/get-url";
import { iconHTML } from "discourse/lib/icon-library";
import UserMenuNotificationItem from "discourse/lib/user-menu/notification-item";
import DRelativeDate from "discourse/ui-kit/d-relative-date";
import { i18n } from "discourse-i18n";

const _beforeLoadMoreCallbacks = [];
export function addBeforeLoadMoreCallback(fn) {
  _beforeLoadMoreCallbacks.push(fn);
}

export function resetBeforeLoadMoreCallbacks() {
  _beforeLoadMoreCallbacks.length = 0;
}

export default class UserNotificationsController extends Controller {
  @service modal;
  @service appEvents;
  @service currentUser;
  @service site;
  @service siteSettings;

  @tracked filter = "all";

  queryParams = ["filter"];

  filterOptions = [
    { id: "all", name: i18n("user.user_notifications.filters.all") },
    { id: "read", name: i18n("user.user_notifications.filters.read") },
    { id: "unread", name: i18n("user.user_notifications.filters.unread") },
  ];

  get isFiltered() {
    return this.filter && this.filter !== "all";
  }

  get items() {
    return this.model.content.map((notification) => {
      const props = {
        appEvents: this.appEvents,
        currentUser: this.currentUser,
        siteSettings: this.siteSettings,
        site: this.site,
        notification,
        endComponent: curryComponent(
          DRelativeDate,
          { date: notification.created_at },
          getOwner(this)
        ),
      };
      return new UserMenuNotificationItem(props);
    });
  }

  get allNotificationsRead() {
    return !this.model.content.some(
      (notification) => !notification.get("read")
    );
  }

  get doesNotHaveNotifications() {
    return (
      !this.model.loading && !this.isFiltered && this.model.content.length === 0
    );
  }

  get nothingFound() {
    return this.isFiltered && this.model.content.length === 0;
  }

  get emptyStateBody() {
    return trustHTML(
      i18n("user.no_notifications_page_body", {
        preferencesUrl: getURL("/my/preferences/notifications"),
        icon: iconHTML("bell"),
      })
    );
  }

  async markRead() {
    await ajax("/notifications/mark-read", { type: "PUT" });
    this.model.content.forEach((notification) =>
      notification.set("read", true)
    );
  }

  @action
  updateFilter(value) {
    this.filter = value;
  }

  @action
  async resetNew() {
    if (this.currentUser.unread_high_priority_notifications > 0) {
      this.modal.show(DismissNotificationConfirmationModal, {
        model: {
          confirmationMessage: cappedCountText(
            "notifications.dismiss_confirmation.body.default",
            this.currentUser.unread_high_priority_notifications
          ),
          dismissNotifications: () => this.markRead(),
        },
      });
    } else {
      this.markRead();
    }
  }

  @action
  loadMore() {
    if (
      _beforeLoadMoreCallbacks.length &&
      !_beforeLoadMoreCallbacks.some((fn) => fn(this))
    ) {
      // Return early if any callbacks return false, short-circuiting the default loading more logic
      return;
    }

    this.model.loadMore();
  }
}
