import { tracked } from "@glimmer/tracking";
import { set } from "@ember/object";
import { dependentKeyCompat } from "@ember/object/compat";
import UserMenuNotificationsList from "discourse/components/user-menu/notifications-list";
import { arraySortedByProperties } from "discourse/lib/array-tools";
import { cappedCountText } from "discourse/lib/capped-count";
import { i18n } from "discourse-i18n";
import UserMenuAssignsListEmptyState from "./assigns-list-empty-state.gjs";

export default class UserMenuAssignNotificationsList extends UserMenuNotificationsList {
  get dismissTypes() {
    return this.filterByTypes;
  }

  get showDismiss() {
    return this._unreadAssignedNotificationsCount > 0;
  }

  get dismissTitle() {
    return i18n("user.dismiss_assigned_tooltip");
  }

  get showAllHref() {
    return `${this.currentUser.path}/activity/assigned`;
  }

  get showAllTitle() {
    return i18n("user_menu.view_all_assigned");
  }

  get itemsCacheKey() {
    return "user-menu-assigns-tab";
  }

  get emptyStateComponent() {
    return UserMenuAssignsListEmptyState;
  }

  get alwaysRenderDismissConfirmation() {
    return true;
  }

  get _unreadAssignedNotificationsCount() {
    const key = `grouped_unread_notifications.${this.site.notification_types.assigned}`;
    // we're retrieving the value with get() so that Ember tracks the property
    // and re-renders the UI when it changes.
    // we can stop using `get()` when the User model is refactored into native
    // class with @tracked properties.
    return this.currentUser.get(key) || 0;
  }

  get dismissConfirmationText() {
    return cappedCountText(
      "notifications.dismiss_confirmation.body.assigns",
      this._unreadAssignedNotificationsCount
    );
  }

  async fetchItems() {
    return new SortedItems(await super.fetchItems()).sortedItems;
  }
}

class SortedItems {
  @tracked items;
  @tracked
  itemsSorting = [
    "notification.read",
    "notification.topic_bumped_at:desc",
    "notification.created_at:desc",
  ];

  constructor(items) {
    set(this, "items", items);
  }

  @dependentKeyCompat
  get sortedItems() {
    return arraySortedByProperties(this.items, this.itemsSorting);
  }
}
