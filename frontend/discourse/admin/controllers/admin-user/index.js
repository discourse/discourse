import { tracked } from "@glimmer/tracking";
import Controller from "@ember/controller";
import { action, computed } from "@ember/object";
import { service } from "@ember/service";
import { trustHTML } from "@ember/template";
import { isEmpty } from "@ember/utils";
import AdminUserUpcomingChanges from "discourse/admin/components/admin-user-upcoming-changes";
import { adminPageRoute } from "discourse/admin/lib/admin-detail-routes";
import AdminUser from "discourse/admin/models/admin-user";
import adminUserPath from "discourse/lib/admin-user-path";
import { ajax } from "discourse/lib/ajax";
import { popupAjaxError } from "discourse/lib/ajax-error";
import CanCheckEmailsHelper from "discourse/lib/can-check-emails-helper";
import getURL from "discourse/lib/get-url";
import { deepEqual } from "discourse/lib/object";
import DiscourseURL, { groupPath, userPath } from "discourse/lib/url";
import { i18n } from "discourse-i18n";
import DeletePostsConfirmationModal from "../../components/modal/delete-posts-confirmation.gjs";
import MergeUsersConfirmationModal from "../../components/modal/merge-users-confirmation.gjs";
import MergeUsersProgressModal from "../../components/modal/merge-users-progress.gjs";
import MergeUsersPromptModal from "../../components/modal/merge-users-prompt.gjs";

export default class AdminUserIndexController extends Controller {
  @service router;
  @service dialog;
  @service adminTools;
  @service siteSettings;
  @service modal;

  /** @type {number[] | null} */
  @tracked customGroupIdsBuffer = null;
  @tracked savingBotInteractivity = false;
  @tracked savingTrustLevelLock = false;

  /** @type {number | null | undefined} */
  originalPrimaryGroupId = null;

  /** @type {{ id: number, name: string, full_name?: string, display_name?: string, automatic: boolean, flair_url?: string | null, flair_bg_color?: string | null, flair_color?: string | null }[] | null} */
  availableGroups = null;
  userTitleValue = null;

  /** @type {string | null} */
  ssoExternalEmail = null;

  /** @type {string | null} */
  ssoLastPayload = null;
  isLoading = false;

  // Another user's page: under the All users tab while the new navigation is
  // on.
  get userRoute() {
    return adminPageRoute("adminUser", [], this.siteSettings).route;
  }

  get badgesRoute() {
    return adminPageRoute("adminUser.badges", [], this.siteSettings).route;
  }

  get tl3RequirementsRoute() {
    return adminPageRoute("adminUser.tl3Requirements", [], this.siteSettings)
      .route;
  }

  get apiKeyQueryParams() {
    return {
      username: this.model.username,
      created_by_id: null,
      created_from: null,
      created_through: null,
    };
  }

  @computed("model.id")
  get isBot() {
    return Number.isInteger(this.model?.id) && this.model.id <= 0;
  }

  @computed("isBot", "model.id", "currentUser.admin")
  get canChangeBotInteractivity() {
    return this.currentUser.admin && this.isBot && this.model.id !== -1;
  }

  @computed("siteSettings.enable_badges")
  get showBadges() {
    return this.siteSettings.enable_badges;
  }

  @computed("siteSettings.moderators_view_emails")
  get canModeratorsViewEmails() {
    return this.siteSettings.moderators_view_emails;
  }

  @computed("model.manual_locked_trust_level")
  get hasLockedTrustLevel() {
    return !isEmpty(this.model?.manual_locked_trust_level);
  }

  @computed("originalPrimaryGroupId", "model.primary_group_id")
  get primaryGroupDirty() {
    return !deepEqual(
      this.originalPrimaryGroupId,
      this.model?.primary_group_id
    );
  }

  @computed("model.second_factor_enabled", "model.can_disable_second_factor")
  get canDisableSecondFactor() {
    return (
      this.model?.second_factor_enabled && this.model?.can_disable_second_factor
    );
  }

  @computed("model.username_lower")
  get preferencesPath() {
    return userPath(`${this.model?.username_lower}/preferences`);
  }

  get customGroupIds() {
    return this.model.customGroups.map((group) => group.id);
  }

  get customGroupsDirty() {
    const buffer = this.customGroupIdsBuffer;
    const original = this.customGroupIds;

    if (buffer === null) {
      return false;
    }

    return buffer.length === original.length
      ? buffer.some((id) => !original.includes(id))
      : true;
  }

  get automaticGroups() {
    return this.model.automaticGroups
      .map((group) => {
        const name = trustHTML(group.name);
        return `<a href="${groupPath(name)}">${name}</a>`;
      })
      .join(", ");
  }

  get associatedAccountsLoaded() {
    return typeof this.model.associated_accounts !== "undefined";
  }

  get associatedAccounts() {
    return this.model.associated_accounts
      ?.map((provider) => `${provider.name} (${provider.description})`)
      ?.join(", ");
  }

  @computed("model.user_fields.[]")
  get userFields() {
    return this.site.collectUserFields(this.model?.user_fields);
  }

  @computed("model.can_delete_all_posts", "model.admin", "model.post_count")
  get deleteAllPostsExplanation() {
    if (this.model?.can_delete_all_posts) {
      return null;
    } else if (this.model?.admin) {
      return i18n("admin.user.delete_posts_forbidden_because_admin");
    } else if (
      this.model?.post_count > this.siteSettings.delete_all_posts_max
    ) {
      return i18n("admin.user.cant_delete_all_too_many_posts", {
        count: this.siteSettings.delete_all_posts_max,
      });
    } else {
      return i18n("admin.user.cant_delete_all_posts", {
        count: this.siteSettings.delete_user_max_post_age,
      });
    }
  }

  @computed("model.canBeDeleted", "model.admin", "model.bot_roles")
  get deleteExplanation() {
    if (this.model?.canBeDeleted) {
      return null;
    } else if (this.model?.admin) {
      return this.model.bot_roles?.admin.can_revoke
        ? i18n("admin.bot_roles.revoke_before_delete")
        : i18n("admin.user.delete_forbidden_because_admin");
    } else {
      return i18n("admin.user.delete_forbidden", {
        count: this.siteSettings.delete_user_max_post_age,
      });
    }
  }

  @computed("model.username")
  get postEditsByEditorFilter() {
    return { editor: this.model?.username };
  }

  @computed("model.id", "currentUser.id")
  get canCheckEmails() {
    return new CanCheckEmailsHelper(
      this.model.id,
      this.canModeratorsViewEmails,
      this.currentUser
    ).canCheckEmails;
  }

  @computed("model.id", "currentUser.id")
  get canAdminCheckEmails() {
    return new CanCheckEmailsHelper(
      this.model.id,
      this.canModeratorsViewEmails,
      this.currentUser
    ).canAdminCheckEmails;
  }

  @computed("ssoLastPayload")
  get ssoPayload() {
    return this.ssoLastPayload.split("&");
  }

  get deleteUserOptions() {
    return this.adminTools.deleteUserOptions;
  }

  groupAdded(added) {
    return this.model
      .groupAdded(added)
      .catch(() => this.dialog.alert(i18n("generic_error")));
  }

  groupRemoved(groupId) {
    return this.model
      .groupRemoved(groupId)
      .then(() => {
        if (groupId === this.originalPrimaryGroupId) {
          this.set("originalPrimaryGroupId", null);
        }
      })
      .catch(() => this.dialog.alert(i18n("generic_error")));
  }

  @action
  openUserUpcomingChanges() {
    this.modal.show(AdminUserUpcomingChanges, {
      model: {
        user: this.model,
      },
    });
  }

  @action
  impersonate() {
    this.set("isLoading", true);

    return this.model
      .impersonate()
      .then(() => DiscourseURL.redirectTo("/"))
      .catch((e) => {
        const status = e.jqXHR.status;

        if (status === 404) {
          this.dialog.alert(i18n("admin.impersonate.not_found"));
        } else if (status === 403) {
          this.dialog.alert(i18n("admin.impersonate.invalid"));
        } else {
          this.dialog.alert(i18n("admin.impersonate.error"));
        }

        this.set("isLoading", false);
      });
  }

  @action
  logOut() {
    return this.model
      .logOut()
      .then(() => this.dialog.alert(i18n("admin.user.logged_out")));
  }

  @action
  resetBounceScore() {
    return this.model.resetBounceScore();
  }

  @action
  approve() {
    return this.model.approve(this.currentUser);
  }

  @action
  deactivate() {
    return this.model
      .deactivate()
      .then(() =>
        this.model.setProperties({ active: false, can_activate: true })
      )
      .catch((e) => {
        const error = i18n("admin.user.deactivate_failed", {
          error: this._formatError(e),
        });
        this.dialog.alert(error);
      });
  }

  @action
  sendActivationEmail() {
    return this.model
      .sendActivationEmail()
      .then(() => this.dialog.alert(i18n("admin.user.activation_email_sent")))
      .catch(popupAjaxError);
  }

  @action
  activate() {
    return this.model
      .activate()
      .then(() =>
        this.model.setProperties({
          active: true,
          can_deactivate: !this.model.staff,
        })
      )
      .catch((e) => {
        const error = i18n("admin.user.activate_failed", {
          error: this._formatError(e),
        });
        this.dialog.alert(error);
      });
  }

  @action
  refreshBotRoles() {
    return this.model.loadDetails({ force: true });
  }

  @action
  revokeAdmin() {
    return this.model.revokeAdmin();
  }

  @action
  grantAdmin() {
    return this.model
      .grantAdmin()
      .then((result) => {
        if (result.email_confirmation_required) {
          this.dialog.alert(i18n("admin.user.grant_admin_confirm"));
        }
      })
      .catch((error) => {
        const nonce = error.jqXHR?.responseJSON.second_factor_challenge_nonce;
        if (nonce) {
          this.router.transitionTo("second-factor-auth", {
            queryParams: { nonce },
          });
        } else {
          popupAjaxError(error);
        }
      });
  }

  @action
  revokeModeration() {
    return this.model.revokeModeration();
  }

  @action
  grantModeration() {
    return this.dialog.yesNoConfirm({
      message: i18n("admin.user.grant_moderation_confirm", {
        username: this.model.username,
      }),
      didConfirm: () => this.model.grantModeration(),
    });
  }

  @action
  saveTrustLevel() {
    return this.model
      .saveTrustLevel()
      .then(() => window.location.reload())
      .catch((e) => {
        let error;
        if (e.jqXHR.responseJSON && e.jqXHR.responseJSON.errors) {
          error = e.jqXHR.responseJSON.errors[0];
        }
        error =
          error ||
          i18n("admin.user.trust_level_change_failed", {
            error: this._formatError(e),
          });
        this.dialog.alert(error);
      });
  }

  @action
  restoreTrustLevel() {
    return this.model.restoreTrustLevel();
  }

  @action
  async lockTrustLevel(locked) {
    const user = this.model;
    this.savingTrustLevelLock = true;
    try {
      await user.lockTrustLevel(locked);
      await user.loadDetails({ force: true });
      user.setOriginalTrustLevel();
    } catch (e) {
      this.dialog.alert(
        e.jqXHR?.responseJSON?.errors?.[0] ||
          i18n("admin.user.trust_level_change_failed", {
            error: this._formatError(e),
          })
      );
    } finally {
      this.savingTrustLevelLock = false;
    }
  }

  @action
  unsilence() {
    return this.model.unsilence();
  }

  @action
  silence() {
    return this.model.silence();
  }

  @action
  deleteAssociatedAccounts() {
    this.dialog.yesNoConfirm({
      message: i18n("admin.user.delete_associated_accounts_confirm"),
      didConfirm: () => {
        this.model.deleteAssociatedAccounts().catch(popupAjaxError);
      },
    });
  }

  @action
  anonymize() {
    const user = this.model;

    const performAnonymize = () => {
      this.model
        .anonymize()
        .then((data) => {
          if (data.success) {
            if (data.username) {
              document.location = getURL(
                adminUserPath(user.get("id"), data.username)
              );
            } else {
              document.location = getURL("/admin/users/list/active");
            }
          } else {
            this.dialog.alert(i18n("admin.user.anonymize_failed"));
            if (data.user) {
              user.setProperties(data.user);
            }
          }
        })
        .catch(() => this.dialog.alert(i18n("admin.user.anonymize_failed")));
    };

    this.dialog.alert({
      message: i18n("admin.user.anonymize_confirm"),
      class: "delete-user-modal",
      buttons: [
        {
          icon: "triangle-exclamation",
          label: i18n("admin.user.anonymize_yes"),
          class: "btn-danger",
          action: () => performAnonymize(),
        },
        {
          label: i18n("composer.cancel"),
        },
      ],
    });
  }

  @action
  disableSecondFactor() {
    this.dialog.yesNoConfirm({
      message: i18n("admin.user.disable_second_factor_confirm"),
      didConfirm: () => {
        return this.model.disableSecondFactor();
      },
    });
  }

  @action
  clearPenaltyHistory() {
    const user = this.model;
    const path = `/admin/users/${user.get("id")}/penalty_history`;

    return ajax(path, { type: "DELETE" })
      .then(() => user.set("tl3_requirements.penalty_counts.total", 0))
      .catch(popupAjaxError);
  }

  @action
  destroyUser(optionId) {
    const postCount = this.model.post_count;
    const maxPostCount = this.siteSettings.delete_all_posts_max;
    const location = document.location.pathname;

    this.adminTools.showDeleteUserModal(this.model.id, optionId, {
      deletePosts: postCount <= maxPostCount,
      onDeleted: () => {
        if (/^\/admin\/users\/list\//.test(location)) {
          document.location = location;
        } else {
          document.location = getURL("/admin/users/list/active");
        }
      },
    });
  }

  @action
  promptTargetUser() {
    this.modal.show(MergeUsersPromptModal, {
      model: {
        user: this.model,
        showMergeConfirmation: this.showMergeConfirmation,
      },
    });
  }

  @action
  showMergeConfirmation(targetUsername) {
    this.modal.show(MergeUsersConfirmationModal, {
      model: {
        username: this.model.username,
        targetUsername,
        merge: this.merge,
      },
    });
  }

  @action
  merge(targetUsername) {
    const user = this.model;
    const location = document.location.pathname;

    let formData = { context: location };

    if (targetUsername) {
      formData["target_username"] = targetUsername;
    }

    this.model
      .merge(formData)
      .then((response) => {
        if (response.success) {
          this.modal.show(MergeUsersProgressModal);
        } else {
          this.dialog.alert(i18n("admin.user.merge_failed"));
        }
      })
      .catch(() => {
        AdminUser.find(user.id).then((u) => user.setProperties(u));
        this.dialog.alert(i18n("admin.user.merge_failed"));
      });
  }

  @action
  viewActionLogs() {
    this.adminTools.showActionLogs(this, {
      target_user: this.get("model.username"),
    });
  }

  @action
  showSuspendModal() {
    this.adminTools.showSuspendModal(this.model);
  }

  @action
  unsuspend() {
    this.model.unsuspend().catch(popupAjaxError);
  }

  @action
  showSilenceModal() {
    this.adminTools.showSilenceModal(this.model);
  }

  @action
  async toggleBotInteractivity() {
    if (!this.canChangeBotInteractivity || this.savingBotInteractivity) {
      return;
    }

    const model = this.model;
    const interactiveBot = !model.interactive_bot;
    this.savingBotInteractivity = true;
    try {
      await ajax(`/admin/users/${model.id}/interactive_bot.json`, {
        type: "PUT",
        contentType: "application/json",
        data: JSON.stringify({ interactive_bot: interactiveBot }),
      });
      model.set("interactive_bot", interactiveBot);
    } catch (error) {
      popupAjaxError(error);
    } finally {
      this.savingBotInteractivity = false;
    }
  }

  @action
  toggleEditing(field) {
    this.toggleProperty(field);
  }

  @action
  saveUsername(newUsername) {
    const oldUsername = this.get("model.username");
    this.set("model.username", newUsername);

    const path = `/users/${oldUsername.toLowerCase()}/preferences/username`;

    return ajax(path, { data: { new_username: newUsername }, type: "PUT" })
      .catch((e) => {
        this.set("model.username", oldUsername);
        popupAjaxError(e);
      })
      .finally(() => this.toggleProperty("editingUsername"));
  }

  @action
  saveName(newName) {
    const oldName = this.get("model.name");
    this.set("model.name", newName);

    const path = userPath(`${this.get("model.username").toLowerCase()}.json`);

    return ajax(path, { data: { name: newName }, type: "PUT" })
      .catch((e) => {
        this.set("model.name", oldName);
        popupAjaxError(e);
      })
      .finally(() => this.toggleProperty("editingName"));
  }

  @action
  saveTitle(newTitle) {
    const oldTitle = this.get("model.title");
    this.set("model.title", newTitle);

    const path = userPath(`${this.get("model.username").toLowerCase()}.json`);

    return ajax(path, { data: { title: newTitle }, type: "PUT" })
      .catch((e) => {
        this.set("model.title", oldTitle);
        popupAjaxError(e);
      })
      .finally(() => this.toggleProperty("editingTitle"));
  }

  @action
  async saveCustomGroups() {
    const currentIds = this.customGroupIds;
    const bufferedIds = this.customGroupIdsBuffer;
    const availableGroups = this.availableGroups;

    const addedIds = bufferedIds.filter((id) => !currentIds.includes(id));
    for (const id of addedIds) {
      await this.groupAdded(availableGroups.find((value) => value.id === id));
    }

    const removedIds = currentIds.filter((id) => !bufferedIds.includes(id));
    for (const id of removedIds) {
      await this.groupRemoved(id);
    }

    this.resetCustomGroups();
  }

  @action
  resetCustomGroups() {
    this.customGroupIdsBuffer = this.model.customGroups.map(
      (group) => group.id
    );
  }

  @action
  updateCustomGroupIds(groupIds) {
    this.customGroupIdsBuffer = groupIds;
  }

  @action
  savePrimaryGroup() {
    const primaryGroupId = this.get("model.primary_group_id");
    const path = `/admin/users/${this.get("model.id")}/primary_group`;

    return ajax(path, {
      type: "PUT",
      data: { primary_group_id: primaryGroupId },
    })
      .then(() => this.set("originalPrimaryGroupId", primaryGroupId))
      .catch(() => this.dialog.alert(i18n("generic_error")));
  }

  @action
  resetPrimaryGroup() {
    this.set("model.primary_group_id", this.originalPrimaryGroupId);
  }

  @action
  deleteSSORecord() {
    return this.dialog.yesNoConfirm({
      message: i18n("admin.user.discourse_connect.confirm_delete"),
      didConfirm: () => this.model.deleteSSORecord(),
    });
  }

  @action
  checkSsoEmail() {
    return ajax(userPath(`${this.model.username_lower}/sso-email.json`), {
      data: { context: window.location.pathname },
    }).then((result) => {
      if (result) {
        this.set("ssoExternalEmail", result.email);
      }
    });
  }

  @action
  checkSsoPayload() {
    return ajax(userPath(`${this.model.username_lower}/sso-payload.json`), {
      data: { context: window.location.pathname },
    }).then((result) => {
      if (result) {
        this.set("ssoLastPayload", result.payload);
      }
    });
  }

  @action
  showDeletePostsConfirmation() {
    this.modal.show(DeletePostsConfirmationModal, {
      model: {
        user: this.model,
        deleteAllPosts: () => this.adminTools.deletePostsDecider(this.model),
      },
    });
  }

  @action
  _formatError(event) {
    return `http: ${event.status} - ${event.body}`;
  }
}
