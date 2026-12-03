import Component from "@glimmer/component";
import { array, concat, fn } from "@ember/helper";
import { LinkTo } from "@ember/routing";
import { service } from "@ember/service";
import { trustHTML } from "@ember/template";
import PluginOutlet from "discourse/components/plugin-outlet";
import UserProfileAvatar from "discourse/components/user-profile-avatar";
import formatUsername from "discourse/helpers/format-username";
import lazyHash from "discourse/helpers/lazy-hash";
import routeAction from "discourse/helpers/route-action";
import { duration } from "discourse/lib/formatter";
import { prioritizeNameInUx } from "discourse/lib/settings";
import UserNotificationsDropdown from "discourse/select-kit/components/user-notifications-dropdown";
import DButton from "discourse/ui-kit/d-button";
import DHtmlWithLinks from "discourse/ui-kit/d-html-with-links";
import DUserStat from "discourse/ui-kit/d-user-stat";
import dAgeWithTooltip from "discourse/ui-kit/helpers/d-age-with-tooltip";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import dReplaceEmoji from "discourse/ui-kit/helpers/d-replace-emoji";
import { i18n } from "discourse-i18n";

export default class UserProfileSidebar extends Component {
  @service currentUser;
  @service siteSettings;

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
      ? this.user.username
      : this.user.name;
  }

  get showBio() {
    return (
      this.user.bio_cooked &&
      ((!this.user.suspended && !this.user.silenced) || this.currentUser?.staff)
    );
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

  get showFeaturedTopic() {
    return (
      this.user.featured_topic &&
      this.siteSettings.allow_featured_topic_on_user_profiles
    );
  }

  get stats() {
    const stats = this.args.summary;
    if (!stats?.can_see_summary_stats) {
      return [];
    }

    const linked = (route) => (stats.can_see_user_actions ? route : null);
    const recentTimeRead = stats.recent_time_read;

    return [
      {
        key: "days-visited",
        label: "user.summary.days_visited",
        value: stats.days_visited,
      },
      {
        key: "time-read",
        label: "user.summary.time_read",
        type: "duration",
        value: stats.time_read,
        rawTitle: i18n("user.summary.time_read_title", {
          duration: duration(stats.time_read, { format: "medium" }),
        }),
      },
      recentTimeRead > 0 &&
        recentTimeRead !== stats.time_read && {
          key: "recent-read",
          label: "user.summary.recent_time_read",
          type: "duration",
          value: recentTimeRead,
          rawTitle: i18n("user.summary.recent_time_read_title", {
            duration: duration(recentTimeRead, { format: "medium" }),
          }),
        },
      {
        key: "topics-entered",
        label: "user.summary.topics_entered",
        value: stats.topics_entered,
      },
      {
        key: "posts-read",
        label: "user.summary.posts_read",
        value: stats.posts_read_count,
      },
      {
        key: "likes-given",
        label: "user.summary.likes_given",
        icon: "heart",
        value: stats.likes_given,
        route: linked("userActivity.likesGiven"),
      },
      {
        key: "likes-received",
        label: "user.summary.likes_received",
        icon: "heart",
        value: stats.likes_received,
      },
      stats.bookmark_count && {
        key: "bookmark-count",
        label: "user.summary.bookmark_count",
        value: stats.bookmark_count,
        route: linked("userActivity.bookmarks"),
      },
      {
        key: "topic-count",
        label: "user.summary.topic_count",
        value: stats.topic_count,
        route: linked("userActivity.topics"),
      },
      {
        key: "post-count",
        label: "user.summary.post_count",
        value: stats.post_count,
        route: linked("userActivity.replies"),
      },
    ].filter(Boolean);
  }

  <template>
    <aside
      aria-label={{i18n "user.profile"}}
      class="user-profile-sidebar"
      ...attributes
    >
      <div class="user-profile-sidebar__header">
        <UserProfileAvatar @user={{this.user}} />
        <div class="user-profile-sidebar__name">{{this.primaryName}}</div>
        {{#if this.secondaryName}}
          <div
            class="user-profile-sidebar__secondary-name"
          >{{this.secondaryName}}</div>
        {{/if}}
        {{#if this.user.title}}
          <div class="user-profile-sidebar__title">{{this.user.title}}</div>
        {{/if}}
      </div>

      {{#if this.showBio}}
        <DHtmlWithLinks class="user-profile-sidebar__bio">
          {{trustHTML this.user.bio_cooked}}
        </DHtmlWithLinks>
      {{/if}}

      <div class="user-profile-sidebar__actions">
        {{#if this.canMessage}}
          <DButton
            class="btn-primary"
            @action={{fn (routeAction "composePrivateMessage") this.user}}
            @icon="envelope"
            @label="user.private_message"
          />
        {{/if}}
        {{#if this.canFlag}}
          <DButton
            class="btn-default"
            @action={{@onFlag}}
            @icon="flag"
            @label="flagging_profile.action"
          />
        {{/if}}
        {{#if this.canMuteOrIgnore}}
          <UserNotificationsDropdown
            @updateNotificationLevel={{@onUpdateNotificationLevel}}
            @user={{this.user}}
            @value={{@notificationLevel}}
          />
        {{/if}}
        {{#if @showAdminButton}}
          <a class="btn btn-default" href={{this.user.adminPath}}>
            {{dIcon "wrench"}}
            <span class="d-button-label">{{i18n
                "admin.user.show_admin_profile"
              }}</span>
          </a>
        {{/if}}
      </div>

      {{#if this.staffCounters.length}}
        <ul class="user-profile-sidebar__staff-counters">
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

      <ul class="user-profile-sidebar__details">
        {{#if this.user.location}}
          <li>{{dIcon "location-dot"}} {{this.user.location}}</li>
        {{/if}}
        {{#if this.user.last_seen_at}}
          <li>
            {{dIcon "clock"}}
            {{i18n "user.last_seen"}}
            {{dAgeWithTooltip this.user.last_seen_at format="medium"}}
          </li>
        {{/if}}
        {{#if this.user.website_name}}
          <li>
            {{dIcon "globe"}}
            {{#if this.user.isBasic}}
              <span
                title={{this.user.website}}
              >{{this.user.website_name}}</span>
            {{else}}
              {{! eslint-disable ember/template-link-rel-noopener }}
              <a
                href={{this.user.website}}
                rel="noopener {{unless @removeNoFollow 'nofollow ugc'}}"
                target="_blank"
              >{{this.user.website_name}}</a>
              {{! eslint-enable ember/template-link-rel-noopener }}
            {{/if}}
          </li>
        {{/if}}
      </ul>

      {{#if this.showFeaturedTopic}}
        <section class="user-profile-sidebar__featured-topic">
          <h3>{{i18n "user.featured_topic"}}</h3>
          <LinkTo
            @models={{array
              this.user.featured_topic.slug
              this.user.featured_topic.id
            }}
            @route="topic"
          >{{dReplaceEmoji
              (trustHTML this.user.featured_topic.fancy_title)
            }}</LinkTo>
        </section>
      {{/if}}

      {{#if this.stats.length}}
        <section class="user-profile-sidebar__stats">
          <h3>{{i18n "user.summary.stats"}}</h3>
          <ul>
            {{#each this.stats as |stat|}}
              <li class="stats-{{stat.key}}">
                {{#if stat.route}}
                  <LinkTo @route={{stat.route}}>
                    <DUserStat
                      @icon={{stat.icon}}
                      @label={{stat.label}}
                      @rawTitle={{stat.rawTitle}}
                      @type={{stat.type}}
                      @value={{stat.value}}
                    />
                  </LinkTo>
                {{else}}
                  <DUserStat
                    @icon={{stat.icon}}
                    @label={{stat.label}}
                    @rawTitle={{stat.rawTitle}}
                    @type={{stat.type}}
                    @value={{stat.value}}
                  />
                {{/if}}
              </li>
            {{/each}}
            <PluginOutlet
              @connectorTagName="li"
              @name="user-summary-stat"
              @outletArgs={{lazyHash model=@summary user=this.user}}
            />
          </ul>
        </section>
      {{/if}}

      {{#if this.user.displayGroups.length}}
        <section class="user-profile-sidebar__sgroups">
          <h3>{{i18n "groups.title" count=this.user.displayGroups.length}}</h3>
          <ul>
            {{#each this.user.displayGroups as |group|}}
              <li>
                <LinkTo
                  @model={{group.name}}
                  @route="group"
                >{{group.name}}</LinkTo>
              </li>
            {{/each}}
          </ul>
        </section>
      {{/if}}
    </aside>
  </template>
}
