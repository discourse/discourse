import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { concat } from "@ember/helper";
import { action } from "@ember/object";
import { LinkTo } from "@ember/routing";
import { service } from "@ember/service";
import { trustHTML } from "@ember/template";
import UserStatusModal from "discourse/components/modal/user-status";
import PluginOutlet from "discourse/components/plugin-outlet";
import UserProfileAvatar from "discourse/components/user-profile-avatar";
import DTooltip from "discourse/float-kit/components/d-tooltip";
import formatUsername from "discourse/helpers/format-username";
import lazyHash from "discourse/helpers/lazy-hash";
import routeAction from "discourse/helpers/route-action";
import { prioritizeNameInUx } from "discourse/lib/settings";
import { emojiUnescape } from "discourse/lib/text";
import { escapeExpression } from "discourse/lib/utilities";
import UserNotificationsDropdown from "discourse/select-kit/components/user-notifications-dropdown";
import CollapsedInfo from "discourse/templates/user/collapsed-info";
import DAvatarFlair from "discourse/ui-kit/d-avatar-flair";
import DButton from "discourse/ui-kit/d-button";
import dFormatDate from "discourse/ui-kit/helpers/d-format-date";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import { i18n } from "discourse-i18n";

const MAX_GROUPS = 3;

export default class UserProfileHeader extends Component {
  @service currentUser;
  @service modal;
  @service siteSettings;
  @service userStatus;

  @tracked detailsExpanded = false;

  get user() {
    return this.args.user;
  }

  get viewingSelf() {
    return this.user.username === this.currentUser?.username;
  }

  get showName() {
    return this.siteSettings.enable_names && this.user.name?.trim().length > 0;
  }

  get primaryName() {
    return this.showName && prioritizeNameInUx(this.user.name)
      ? this.user.name
      : formatUsername(this.user.username);
  }

  get secondaryName() {
    if (!this.showName) {
      return;
    }
    return prioritizeNameInUx(this.user.name)
      ? `@${formatUsername(this.user.username)}`
      : this.user.name;
  }

  get hasProfileBackground() {
    return !!this.user.profileBackgroundUrl?.toString();
  }

  get showUserStatus() {
    return (
      this.siteSettings.enable_user_status &&
      (this.user.status || this.viewingSelf)
    );
  }

  get userStatusEmoji() {
    return emojiUnescape(escapeExpression(`:${this.user.status?.emoji}:`));
  }

  get canMessage() {
    return this.user.can_send_private_message_to_user && !this.viewingSelf;
  }

  get canFlag() {
    return (
      this.siteSettings.flaggable_user_profiles &&
      (this.user.available_profile_flag_ids?.length ||
        this.user.can_report_profile_by_email ||
        this.user.can_submit_profile_dsa_notice)
    );
  }

  get canMuteOrIgnore() {
    return this.user.can_ignore_user || this.user.can_mute_user;
  }

  get staffCounters() {
    const user = this.user;
    const consistentAnswers = this.siteSettings.review_queue_consistent_answers;

    return [
      {
        key: "flags_given",
        className: "helpful-flags",
        count: user.number_of_flags_given,
        route: "review",
        query: {
          flagged_by: user.username,
          status: consistentAnswers ? "problem_confirmed" : "approved",
        },
      },
      {
        key: "flags",
        className: "flags",
        count: user.number_of_flags,
        route: "review",
        query: { username: user.username, status: "all" },
      },
      {
        key: "rejected_posts",
        className: "flagged-posts",
        count: user.number_of_rejected_posts,
        route: "review",
        query: {
          username: user.username,
          status: consistentAnswers ? "problem_confirmed" : "rejected",
          type: "ReviewableQueuedPost",
        },
      },
      {
        key: "deleted_posts",
        className: "deleted-posts",
        count: user.number_of_deleted_posts,
        route: "user.deletedPosts",
        models: [user],
      },
      {
        key: "silencings",
        className: "silencings",
        count: user.number_of_silencings,
        route: "adminLogs.staffActionLogs",
        query: {
          filters: { target_user: user.username, action_name: "silence_user" },
        },
      },
      {
        key: "suspensions",
        className: "suspensions",
        count: user.number_of_suspensions,
        route: "adminLogs.staffActionLogs",
        query: {
          filters: { target_user: user.username, action_name: "suspend_user" },
        },
      },
      {
        key: "warnings_received",
        className: "warnings-received",
        count: user.warnings_received_count,
        route: "userPrivateMessages.user.warnings",
        models: [user],
      },
    ].filter((counter) => counter.count);
  }

  get shownGroups() {
    return this.user.filteredGroups.slice(0, MAX_GROUPS);
  }

  get moreGroupsCount() {
    return this.user.filteredGroups.length - this.shownGroups.length;
  }

  @action
  toggleDetails() {
    this.detailsExpanded = !this.detailsExpanded;
  }

  @action
  editUserStatus() {
    this.modal.show(UserStatusModal, {
      model: {
        user: this.user,
        status: this.currentUser.status,
        pauseNotifications: this.currentUser.isInDoNotDisturb(),
        saveAction: (status, pauseNotifications) =>
          this.userStatus.set(status, pauseNotifications),
        deleteAction: () => this.userStatus.clear(),
      },
    });
  }

  <template>
    <div class="user-profile-header" ...attributes>
      {{#if this.staffCounters.length}}
        <ul class="user-profile-header__staff-counters">
          {{#each this.staffCounters as |counter|}}
            <li>
              <LinkTo
                @models={{if counter.models counter.models (array)}}
                @query={{counter.query}}
                @route={{counter.route}}
              >
                {{trustHTML
                  (i18n
                    (concat "user.staff_counters." counter.key)
                    className=counter.className
                    count=counter.count
                  )
                }}
              </LinkTo>
            </li>
          {{/each}}
        </ul>
      {{/if}}

      <div
        class="user-profile-header__main
          {{if this.hasProfileBackground '--has-background'}}"
      >
        <div class="user-profile-header__media">
          {{#if this.hasProfileBackground}}
            <div
              class="user-profile-header__background"
              style={{this.user.profileBackgroundUrl}}
            ></div>
          {{/if}}
          <PluginOutlet
            @name="before-user-profile-avatar"
            @outletArgs={{lazyHash model=this.user}}
          />
          <UserProfileAvatar @user={{this.user}} />
          {{#if this.showUserStatus}}
            {{#if this.user.status}}
              {{#if this.viewingSelf}}
                <button
                  class="user-status"
                  title={{i18n "user_status.edit_status"}}
                  type="button"
                  {{on "click" this.editUserStatus}}
                >
                  {{trustHTML this.userStatusEmoji}}
                  <div class="user-status__description">
                    {{this.user.status.description}}
                  </div>
                  {{dFormatDate this.user.status.ends_at format="tiny"}}
                </button>
              {{else}}
                <div class="user-status">
                  {{trustHTML this.userStatusEmoji}}
                  <div class="user-status__description">
                    {{this.user.status.description}}
                  </div>
                  {{dFormatDate this.user.status.ends_at format="tiny"}}
                </div>
              {{/if}}
            {{else}}
              <button
                class="user-status --empty"
                title={{i18n "user_status.set_custom_status"}}
                type="button"
                {{on "click" this.editUserStatus}}
              >
                {{dIcon "circle-plus"}}
                <div class="user-status__description">
                  {{i18n "user_status.what_are_you_doing"}}
                </div>
              </button>
            {{/if}}
          {{/if}}
        </div>

        <div class="user-profile-header__identity">
          <div class="user-profile-header__name-row">
            <h1 class="user-profile-header__name">{{this.primaryName}}</h1>
            {{#if this.user.suspended}}
              <DTooltip
                class="user-profile-header__restriction --suspended"
                @icon="ban"
              >
                <:content>
                  <div>
                    {{#if this.user.suspendedForever}}
                      <div>{{i18n "user.suspended_permanently"}}</div>
                    {{else}}
                      <div>{{i18n
                          "user.suspended_notice"
                          date=this.user.suspendedTillDate
                        }}</div>
                    {{/if}}
                    {{#if this.user.suspend_reason}}
                      <div>
                        <div>{{i18n "user.suspended_reason"}}</div>
                        <div>{{trustHTML this.user.suspend_reason}}</div>
                      </div>
                    {{/if}}
                  </div>
                </:content>
              </DTooltip>
            {{/if}}
            {{#if this.user.silenced}}
              <DTooltip
                class="user-profile-header__restriction --silenced"
                @icon="microphone-slash"
              >
                <:content>
                  <div>
                    {{#if this.user.silencedForever}}
                      <div>{{i18n "user.silenced_permanently"}}</div>
                    {{else}}
                      <div>{{i18n
                          "user.silenced_notice"
                          date=this.user.silencedTillDate
                        }}</div>
                    {{/if}}
                    {{#if this.user.silence_reason}}
                      <div>
                        <div>{{i18n "user.silenced_reason"}}</div>
                        <div>{{trustHTML this.user.silence_reason}}</div>
                      </div>
                    {{/if}}
                  </div>
                </:content>
              </DTooltip>
            {{/if}}
          </div>

          <PluginOutlet
            @connectorTagName="div"
            @name="user-post-names"
            @outletArgs={{lazyHash model=this.user}}
          />

          {{#if (or this.secondaryName this.user.title this.user.staged)}}
            <div class="user-profile-header__meta">
              {{#if this.secondaryName}}
                <div>{{this.secondaryName}}</div>
              {{/if}}
              {{#if this.user.staged}}
                <div class="dot-separator"></div>
                <div>{{i18n "user.staged"}}</div>
              {{/if}}
              {{#if this.user.title}}
                {{#if (or this.secondaryName this.user.staged)}}
                  <div class="dot-separator"></div>
                {{/if}}
                <div>{{this.user.title}}</div>
              {{/if}}
            </div>
          {{/if}}

          {{#if this.user.filteredGroups.length}}
            <ul class="user-profile-header__groups">
              {{#each this.shownGroups as |group|}}
                <li>
                  <LinkTo
                    class="user-profile-header__group"
                    @model={{group.name}}
                    @route="group"
                  >
                    {{#if group.flair_url}}
                      <DAvatarFlair
                        @flairBgColor={{group.flair_bg_color}}
                        @flairColor={{group.flair_color}}
                        @flairName={{group.name}}
                        @flairUrl={{group.flair_url}}
                      />
                    {{else}}
                      {{dIcon "users"}}
                    {{/if}}
                    <div>{{group.name}}</div>
                  </LinkTo>
                </li>
              {{/each}}
              {{#if this.moreGroupsCount}}
                <li>
                  <LinkTo
                    class="user-profile-header__group --more"
                    @query={{hash username=this.user.username}}
                    @route="groups"
                  >
                    <div>{{i18n
                        "user.profile_sidebar.more_groups"
                        count=this.moreGroupsCount
                      }}</div>
                  </LinkTo>
                </li>
              {{/if}}
            </ul>
          {{/if}}

          <PluginOutlet
            @connectorTagName="div"
            @name="user-profile-primary"
            @outletArgs={{lazyHash model=this.user}}
          />
        </div>

        <ul class="user-profile-header__actions">
          {{#if this.canMessage}}
            <li>
              <DButton
                class="btn-default compose-pm"
                @action={{fn (routeAction "composePrivateMessage") this.user}}
                @icon="envelope"
                @translatedAriaLabel={{i18n
                  "user.private_message_user"
                  username=this.user.username
                }}
                @translatedTitle={{i18n
                  "user.private_message_user"
                  username=this.user.username
                }}
              />
            </li>
          {{/if}}

          <PluginOutlet
            @connectorTagName="li"
            @name="user-profile-controls"
            @outletArgs={{lazyHash model=this.user}}
          />

          <PluginOutlet
            @connectorTagName="li"
            @name="user-profile-admin-actions"
            @outletArgs={{lazyHash model=this.user}}
          />

          {{#if this.canFlag}}
            <li>
              <DButton
                class="btn-default flag-profile"
                @action={{@onFlag}}
                @icon="flag"
                @translatedAriaLabel={{i18n
                  "flagging_profile.flag_user"
                  username=this.user.username
                }}
                @translatedTitle={{if
                  this.currentUser
                  (i18n
                    "flagging_profile.flag_user" username=this.user.username
                  )
                  (i18n "anonymous_flagging.title")
                }}
              />
            </li>
          {{/if}}

          {{#if this.canMuteOrIgnore}}
            <li>
              <UserNotificationsDropdown
                @updateNotificationLevel={{@onUpdateNotificationLevel}}
                @user={{this.user}}
                @value={{@notificationLevel}}
              />
            </li>
          {{/if}}

          {{#if @showAdminButton}}
            <li>
              <DButton
                class="btn-default user-admin"
                @href={{this.user.adminPath}}
                @icon="wrench"
                @translatedAriaLabel={{i18n
                  "admin.user.show_admin_profile_for_user"
                  username=this.user.username
                }}
                @translatedTitle={{i18n
                  "admin.user.show_admin_profile_for_user"
                  username=this.user.username
                }}
              />
            </li>
          {{/if}}

          <li>
            <DButton
              aria-controls="collapsed-info-panel"
              aria-expanded={{if this.detailsExpanded "true" "false"}}
              class="btn-default user-profile-toggle-btn"
              @action={{this.toggleDetails}}
              @ariaLabel={{if
                this.detailsExpanded
                "user.sr_collapse_profile"
                "user.sr_expand_profile"
              }}
              @icon={{if this.detailsExpanded "angles-up" "angles-down"}}
              @title={{if
                this.detailsExpanded
                "user.sr_collapse_profile"
                "user.sr_expand_profile"
              }}
            />
          </li>
        </ul>
      </div>

      <div class="user-profile-header__details">
        <CollapsedInfo
          @adminDelete={{@adminDelete}}
          @adminDeleteOptions={{@adminDeleteOptions}}
          @canCheckEmails={{@canCheckEmails}}
          @canDeleteUser={{@canDeleteUser}}
          @collapsedInfo={{not this.detailsExpanded}}
          @hasTrustLevel={{@hasTrustLevel}}
          @model={{this.user}}
        />
      </div>
    </div>
  </template>
}
