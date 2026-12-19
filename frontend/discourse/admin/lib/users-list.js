import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { setOwner } from "@ember/owner";
import { trackedArray } from "@ember/reactive/collections";
import { service } from "@ember/service";
import BulkUserDeleteConfirmation from "discourse/admin/components/bulk-user-delete-confirmation";
import BulkUserSuspendConfirmation from "discourse/admin/components/bulk-user-suspend-confirmation";
import { adminPageRoute } from "discourse/admin/lib/admin-detail-routes";
import { USER_ACCOUNT_TYPES } from "discourse/admin/lib/user-account-types";
import AdminUser from "discourse/admin/models/admin-user";
import CanCheckEmailsHelper from "discourse/lib/can-check-emails-helper";
import discourseDebounce from "discourse/lib/debounce";
import { bind } from "discourse/lib/decorators";
import { INPUT_DELAY } from "discourse/lib/environment";
import DiscourseURL, { applyQueryParams } from "discourse/lib/url";
import { i18n } from "discourse-i18n";

const MAX_BULK_SELECT_LIMIT = 100;
const USERS_PER_PAGE = 100;

// The admin users list's state: the users of one list (`query`), its filters,
// sort order and bulk selection, and their actions. Today's users list page
// and the All users feature tab each hold their own.
export default class UsersList {
  @service currentUser;
  @service modal;
  @service router;
  @service siteSettings;
  @service toasts;

  @tracked bulkSelect = false;
  @tracked displayBulkActions = false;
  @tracked bulkSelectedUsersMap = {};

  @tracked accountType = USER_ACCOUNT_TYPES.HUMAN;

  /** @type {string | null | undefined} */
  @tracked activation = null;
  @tracked refreshing = false;

  /** @type {string | null | undefined} */
  @tracked listFilter = null;

  /** @type {string | null | undefined} */
  @tracked initialFilter = null;

  /** @type {string | null} */
  @tracked query = null;

  /** @type {string | null | undefined} */
  @tracked order = null;

  /** @type {boolean | string | null | undefined} */
  @tracked asc = null;

  /** @type {HTMLInputElement | null} */
  lastSelected = null;

  #page = 1;
  #refreshSequence = 0;

  #results = trackedArray();
  #canLoadMore = true;
  #onChangeQueryParams;

  @tracked _showEmails = false;

  /**
   * @param {object} owner
   * @param {object} [options]
   * @param {(params: object) => void} [options.onChangeQueryParams] - Writes
   *   the sort order and filters to the URL's query params; without it they
   *   are replaced in today's page URL.
   */
  constructor(owner, { onChangeQueryParams } = {}) {
    setOwner(this, owner);
    this.#onChangeQueryParams = onChangeQueryParams;
  }

  get users() {
    return this.#results.flat();
  }

  // A user's page: under the All users tab while the new navigation is on.
  get userRoute() {
    return adminPageRoute("adminUser", [], this.siteSettings).route;
  }

  get title() {
    return i18n("admin.users.titles." + this.query);
  }

  get columnCount() {
    let colCount = 7; // note that the first column is hardcoded in the template

    if (this.showSource) {
      colCount += 1;
    }

    if (this.showPostCount) {
      colCount += 1;
    }

    if (this.showInteractive) {
      colCount += 1;
    }

    if (!this.showLastEmailed) {
      colCount -= 1;
    }

    if (!this.showReadTime) {
      colCount -= 1;
    }

    if (this.showEmails) {
      colCount += 1;
    }

    if (this.siteSettings.must_approve_users) {
      colCount += 1;
    }

    return colCount;
  }

  get canCheckEmails() {
    if (this.query === "bots") {
      return false;
    }

    return new CanCheckEmailsHelper(
      undefined,
      this.siteSettings.moderators_view_emails,
      this.currentUser
    ).canCheckEmails;
  }

  get showEmails() {
    return this.canCheckEmails && this._showEmails;
  }

  get showLastEmailed() {
    return this.query !== "bots";
  }

  get showInteractive() {
    return this.query === "bots";
  }

  get showPostCount() {
    return this.query === "bots";
  }

  get showReadTime() {
    return this.query !== "bots";
  }

  get showSilenceReason() {
    return this.query === "silenced";
  }

  get showSource() {
    return this.query === "bots" && this.currentUser.admin;
  }

  get showSuspendReason() {
    return this.query === "suspended";
  }

  get showAccountTypeFilter() {
    return this.query === "staff";
  }

  get showActivationFilter() {
    return this.query === "new";
  }

  get showEmptyState() {
    return (
      !this.refreshing &&
      this.users.length === 0 &&
      !this.listFilter &&
      !this.activation &&
      (!this.showAccountTypeFilter ||
        this.accountType === USER_ACCOUNT_TYPES.HUMAN)
    );
  }

  get bulkSelectedUsers() {
    return Object.values(this.bulkSelectedUsersMap);
  }

  /**
   * Shows one list with the filters and sort order of the URL's query params,
   * and loads its first page.
   *
   * @param {string} query - The list: active, new, staff, ….
   * @param {object} [queryParams]
   */
  setup(query, queryParams = {}) {
    const filter = queryParams.filter ?? queryParams.username;
    const accountType = queryParams.account_type;

    this.order = queryParams.order;
    this.asc = queryParams.asc;
    this.listFilter = filter;
    this.initialFilter = filter;
    this.query = query;
    this.accountType =
      query === "staff" &&
      Object.values(USER_ACCOUNT_TYPES).includes(accountType)
        ? accountType
        : USER_ACCOUNT_TYPES.HUMAN;
    this.activation = query === "new" ? queryParams.activation : null;
    this.bulkSelectedUsersMap = {};
    this.displayBulkActions = false;

    return this.resetFilters();
  }

  resetFilters() {
    this.#page = 1;
    this.#results.length = 0;
    this.#canLoadMore = true;
    return this.#refreshUsers();
  }

  stripHtml(html) {
    if (!html) {
      return "";
    }
    const doc = new DOMParser().parseFromString(html, "text/html");
    return doc.body.textContent || "";
  }

  @action
  onListFilterChange(event) {
    this.listFilter = event.target.value;
    discourseDebounce(this, this.resetFilters, INPUT_DELAY);
  }

  @action
  onResetFilters() {
    this.listFilter = null;
    this.activation = null;
    this.accountType = USER_ACCOUNT_TYPES.HUMAN;
    this.#changeQueryParams({
      username: null,
      filter: null,
      activation: null,
      account_type: null,
    });
    this.resetFilters();
  }

  @action
  loadMore() {
    if (this.refreshing) {
      return;
    }
    this.#page += 1;
    this.#refreshUsers();
  }

  @action
  toggleEmailVisibility() {
    this._showEmails = !this._showEmails;
    this.resetFilters();
  }

  @action
  updateOrder(field, asc) {
    this.order = field;
    this.asc = asc;
    this.#changeQueryParams({ order: field, asc });
    this.resetFilters();
  }

  @action
  onAccountTypeChange(value) {
    this.accountType = value;
    this.resetFilters();
  }

  @action
  onActivationChange(value) {
    this.activation = value === "all" ? null : value;
    this.resetFilters();
  }

  @action
  toggleBulkSelect() {
    this.bulkSelect = !this.bulkSelect;
    this.displayBulkActions = false;
    this.bulkSelectedUsersMap = {};
  }

  @action
  bulkSelectAll() {
    const unchecked = [
      ...document.querySelectorAll(
        "input.directory-table__cell-bulk-select:not(:checked)"
      ),
    ];
    const remaining = MAX_BULK_SELECT_LIMIT - this.bulkSelectedUsers.length;
    unchecked.slice(0, remaining).forEach((input) => input.click());

    if (unchecked.length > remaining) {
      this.#showBulkSelectionLimitToast();
    }
  }

  @action
  bulkClearAll() {
    document
      .querySelectorAll("input.directory-table__cell-bulk-select:checked")
      .forEach((input) => input.click());
  }

  @action
  bulkSelectItemToggle(userId, event) {
    if (event.target.checked) {
      if (!this.#canBulkSelectMoreUsers(1)) {
        event.preventDefault();
        this.#showBulkSelectionLimitToast();
        return;
      }

      if (event.shiftKey && this.lastSelected) {
        const list = Array.from(
          document.querySelectorAll(
            "input.directory-table__cell-bulk-select:not([disabled])"
          )
        );
        const lastSelectedIndex = list.indexOf(this.lastSelected);
        if (lastSelectedIndex !== -1) {
          const newSelectedIndex = list.indexOf(event.target);
          const start = Math.min(lastSelectedIndex, newSelectedIndex);
          const end = Math.max(lastSelectedIndex, newSelectedIndex);

          if (!this.#canBulkSelectMoreUsers(end - start)) {
            event.preventDefault();
            this.#showBulkSelectionLimitToast();
            return;
          }

          list.slice(start, end).forEach((input) => {
            input.checked = true;
            this.#addUserToBulkSelection(parseInt(input.dataset.userId, 10));
          });
        }
      }
      this.#addUserToBulkSelection(userId);
      this.lastSelected = event.target;
    } else {
      delete this.bulkSelectedUsersMap[userId];
    }

    this.displayBulkActions = this.bulkSelectedUsers.length > 0;
  }

  @bind
  async afterBulkAction() {
    await this.resetFilters();
    this.bulkSelectedUsersMap = {};
    this.displayBulkActions = false;
  }

  @action
  openBulkDeleteConfirmation() {
    this.#openBulkActionConfirmation({
      canBeActioned: (user) => user.can_be_deleted,
      emptyMessageKey: "admin.users.bulk_actions.no_users_can_be_deleted",
      modal: BulkUserDeleteConfirmation,
    });
  }

  @action
  openBulkSuspendConfirmation() {
    this.#openBulkActionConfirmation({
      canBeActioned: (user) => user.can_be_suspended,
      emptyMessageKey: "admin.users.bulk_actions.no_users_can_be_suspended",
      modal: BulkUserSuspendConfirmation,
    });
  }

  #changeQueryParams(params) {
    if (this.#onChangeQueryParams) {
      this.#onChangeQueryParams(params);
    } else {
      DiscourseURL.replaceState(
        applyQueryParams(this.router.currentURL, params)
      );
    }
  }

  #openBulkActionConfirmation({ canBeActioned, emptyMessageKey, modal }) {
    const userIds = this.bulkSelectedUsers
      .filter(canBeActioned)
      .map((user) => user.id);

    if (userIds.length === 0) {
      this.toasts.error({
        duration: "short",
        data: { message: i18n(emptyMessageKey) },
      });
      return;
    }

    this.modal.show(modal, {
      model: { userIds, afterBulkAction: this.afterBulkAction },
    });
  }

  #addUserToBulkSelection(userId) {
    this.bulkSelectedUsersMap[userId] = this.users.find(
      (user) => user.id === userId
    );
  }

  #canBulkSelectMoreUsers(count) {
    return this.bulkSelectedUsers.length + count <= MAX_BULK_SELECT_LIMIT;
  }

  #showBulkSelectionLimitToast() {
    this.toasts.error({
      duration: "short",
      data: {
        message: i18n("admin.users.bulk_actions.too_many_selected_users", {
          count: MAX_BULK_SELECT_LIMIT,
        }),
      },
    });
  }

  #refreshUsers() {
    if (!this.#canLoadMore) {
      return;
    }

    const page = this.#page;
    const sequence = ++this.#refreshSequence;
    this.refreshing = true;

    return AdminUser.findAll(this.query, {
      filter: this.listFilter,
      show_emails: this.showEmails,
      order: this.order,
      asc: this.asc,
      activation: this.activation,
      account_type: this.showAccountTypeFilter ? this.accountType : undefined,
      page,
    })
      .then((result) => {
        // A newer filter refresh can finish before an older request.
        if (sequence !== this.#refreshSequence) {
          return;
        }

        this.#results[page] = result;
        if (result.length < USERS_PER_PAGE) {
          this.#canLoadMore = false;
        }
      })
      .finally(() => {
        if (sequence === this.#refreshSequence) {
          this.refreshing = false;
        }
      });
  }
}
