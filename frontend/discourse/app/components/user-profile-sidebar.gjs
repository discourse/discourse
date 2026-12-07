import Component from "@glimmer/component";
import { array, concat, fn, hash } from "@ember/helper";
import { LinkTo } from "@ember/routing";
import { service } from "@ember/service";
import { trustHTML } from "@ember/template";
import PluginOutlet from "discourse/components/plugin-outlet";
import UserProfileAvatar from "discourse/components/user-profile-avatar";
import DTooltip from "discourse/float-kit/components/d-tooltip";
import formatUsername from "discourse/helpers/format-username";
import lazyHash from "discourse/helpers/lazy-hash";
import routeAction from "discourse/helpers/route-action";
import { prioritizeNameInUx } from "discourse/lib/settings";
import { applyValueTransformer } from "discourse/lib/transformer";
import Category from "discourse/models/category";
import UserNotificationsDropdown from "discourse/select-kit/components/user-notifications-dropdown";
import DAvatarFlair from "discourse/ui-kit/d-avatar-flair";
import DButton from "discourse/ui-kit/d-button";
import DHtmlWithLinks from "discourse/ui-kit/d-html-with-links";
import dAgeWithTooltip from "discourse/ui-kit/helpers/d-age-with-tooltip";
import dCategoryLink from "discourse/ui-kit/helpers/d-category-link";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import dReplaceEmoji from "discourse/ui-kit/helpers/d-replace-emoji";
import I18n, { i18n } from "discourse-i18n";

const MAX_GROUPS = 3;
const WEEKS_PER_MONTH = 52 / 12;
const WEEK_IN_MS = 7 * 24 * 60 * 60 * 1000;

export default class UserProfileSidebar extends Component {
  @service currentUser;
  @service site;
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
      : `@${formatUsername(this.user.username)}`;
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

  get trustLevelSegments() {
    return this.#maxTrustLevel
      ? Array.from({ length: this.#maxTrustLevel }, (_, index) => ({
          filled: index < this.user.trust_level,
        }))
      : [];
  }

  get trustLevelOf() {
    return i18n("user.profile_sidebar.trust_level_of", {
      level: this.user.trust_level,
      max: this.#maxTrustLevel,
    });
  }

  get #maxTrustLevel() {
    return Math.max(...this.site.trustLevels.map((level) => level.id));
  }

  get featuredTopicCategory() {
    return Category.findById(this.user.featured_topic.category_id);
  }

  get featuredTopicReplies() {
    const count = Math.max(this.user.featured_topic.posts_count - 1, 0);
    const formatted = I18n.toNumber(count, { precision: 0 });
    return {
      value: formatted,
      label: i18n("user.profile_sidebar.featured_topic_replies", {
        count,
        formatted_number: formatted,
      }),
    };
  }

  get featuredTopicLikes() {
    const count = this.user.featured_topic.like_count;
    const formatted = I18n.toNumber(count, { precision: 0 });
    return {
      value: formatted,
      label: i18n("user.profile_sidebar.featured_topic_likes", {
        count,
        formatted_number: formatted,
      }),
    };
  }

  get shownGroups() {
    return this.user.filteredGroups.slice(0, MAX_GROUPS);
  }

  get moreGroupsCount() {
    return this.user.filteredGroups.length - this.shownGroups.length;
  }

  get stats() {
    const stats = this.args.summary;
    if (!stats?.can_see_summary_stats) {
      return [];
    }

    const format = (value, precision = 0) => {
      const rounded = Number(value.toFixed(precision));
      return I18n.toNumber(rounded, {
        precision: Number.isInteger(rounded) ? 0 : precision,
      });
    };
    const posts = stats.topic_count + stats.post_count;
    const weeksSinceJoined = Math.max(
      (Date.now() - new Date(this.user.created_at)) / WEEK_IN_MS,
      1
    );
    const visitsPerWeek = Math.min(stats.days_visited / weeksSinceJoined, 7);

    const hasVisited = stats.days_visited > 0;

    const rows = [
      {
        key: "visits",
        label: i18n("user.profile_sidebar.visits"),
        value: hasVisited
          ? this.#visitsValue(visitsPerWeek, format)
          : format(0),
        qualifier: hasVisited && i18n("user.profile_sidebar.average"),
        help:
          hasVisited &&
          i18n("user.profile_sidebar.days_in_total", {
            count: stats.days_visited,
            formatted_number: format(stats.days_visited),
          }),
      },
      {
        key: "topics-started",
        label: i18n("user.profile_sidebar.topics_started"),
        value: format(stats.topic_count),
      },
      {
        key: "replies",
        label: i18n("user.profile_sidebar.replies"),
        value: format(stats.post_count),
        help: this.#repliesPerVisit(stats, format),
      },
      {
        key: "likes-per-post",
        label: i18n("user.profile_sidebar.likes_per_post"),
        value: format(posts > 0 ? stats.likes_received / posts : 0, 1),
      },
    ];

    return applyValueTransformer("user-profile-sidebar-stats", rows, {
      summary: stats,
      user: this.user,
    });
  }

  #visitsValue(perWeek, format) {
    if (perWeek >= 1) {
      return i18n("user.profile_sidebar.visits_per_week", {
        count: Number(perWeek.toFixed(1)),
        formatted_number: format(perWeek, 1),
      });
    }

    const perMonth = perWeek * WEEKS_PER_MONTH;
    if (perMonth >= 1) {
      return i18n("user.profile_sidebar.visits_per_month", {
        count: Number(perMonth.toFixed(1)),
        formatted_number: format(perMonth, 1),
      });
    }

    return i18n("user.profile_sidebar.visits_less_than_monthly");
  }

  #repliesPerVisit(stats, format) {
    if (!stats.post_count || !stats.days_visited) {
      return;
    }

    const perVisit = stats.post_count / stats.days_visited;
    if (perVisit >= 1) {
      return i18n("user.profile_sidebar.replies_per_visit", {
        formatted_number: format(perVisit),
      });
    }

    return i18n("user.profile_sidebar.visits_per_reply", {
      formatted_number: format(1 / perVisit),
    });
  }

  <template>
    <aside
      aria-label={{i18n "user.profile"}}
      class="user-profile-sidebar"
      ...attributes
    >
      <div
        class="user-profile-sidebar__header
          {{if this.hasProfileBackground '--has-background'}}"
      >
        {{#if this.hasProfileBackground}}
          <div
            class="user-profile-sidebar__background"
            style={{this.user.profileBackgroundUrl}}
          ></div>
        {{/if}}
        {{#if (or this.user.suspended this.user.silenced)}}
          <div class="user-profile-sidebar__status">
            {{#if this.user.suspended}}
              <DTooltip
                class="user-profile-sidebar__status-icon --suspended"
                @icon="ban"
              >
                <:content>
                  <div class="user-profile-sidebar__status-content">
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
                        <span>{{i18n "user.suspended_reason"}}</span>
                        <span>{{trustHTML this.user.suspend_reason}}</span>
                      </div>
                    {{/if}}
                  </div>
                </:content>
              </DTooltip>
            {{/if}}
            {{#if this.user.silenced}}
              <DTooltip
                class="user-profile-sidebar__status-icon --silenced"
                @icon="microphone-slash"
              >
                <:content>
                  <div class="user-profile-sidebar__status-content">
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
                        <span>{{i18n "user.silenced_reason"}}</span>
                        <span>{{trustHTML this.user.silence_reason}}</span>
                      </div>
                    {{/if}}
                  </div>
                </:content>
              </DTooltip>
            {{/if}}
          </div>
        {{/if}}
        <UserProfileAvatar @user={{this.user}} />
        <div class="user-profile-sidebar__admin">
          <PluginOutlet
            @name="user-profile-admin-actions"
            @outletArgs={{lazyHash model=this.user}}
          />
          {{#if @showAdminButton}}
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
          {{/if}}
        </div>
        <div class="user-profile-sidebar__name">{{this.primaryName}}</div>
        {{#if (or this.secondaryName this.user.title)}}
          <div class="user-profile-sidebar__meta">
            {{#if this.secondaryName}}
              <div
                class="user-profile-sidebar__secondary-name"
              >{{this.secondaryName}}</div>
            {{/if}}
            {{#if this.user.title}}
              {{#if this.secondaryName}}
                <div class="dot-separator"></div>
              {{/if}}
              <div class="user-profile-sidebar__title">{{this.user.title}}</div>
            {{/if}}
          </div>
        {{/if}}
      </div>

      {{#if this.showBio}}
        <DHtmlWithLinks class="user-profile-sidebar__bio">
          {{trustHTML this.user.bio_cooked}}
        </DHtmlWithLinks>
      {{/if}}

      <ul class="user-profile-sidebar__actions">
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
                (i18n "flagging_profile.flag_user" username=this.user.username)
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
      </ul>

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

      {{#if
        (or this.user.location this.user.last_seen_at this.user.website_name)
      }}
        <ul class="user-profile-sidebar__details">
          {{#if this.user.location}}
            <li>
              {{dIcon "location-dot"}}
              <div>{{this.user.location}}</div>
            </li>
          {{/if}}
          {{#if this.user.last_seen_at}}
            <li>
              {{dIcon "clock"}}
              <div>
                {{i18n "user.last_seen"}}
                {{dAgeWithTooltip this.user.last_seen_at format="medium"}}
              </div>
            </li>
          {{/if}}
          {{#if this.user.website_name}}
            <li>
              {{dIcon "globe"}}
              {{#if this.user.isBasic}}
                <div
                  title={{this.user.website}}
                >{{this.user.website_name}}</div>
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
      {{/if}}

      {{#if this.user.trustLevel}}
        <section class="user-profile-sidebar__section --trust-level">
          <div class="user-trust-level --tl-{{this.user.trust_level}}">
            <div class="user-trust-level__icon">{{dIcon "shield-halved"}}</div>
            <div class="user-trust-level__name">
              {{this.user.trustLevel.name}}
            </div>
            <div class="user-trust-level__level">
              {{this.trustLevelOf}}
            </div>
            <ol class="user-trust-level__segments">
              {{#each this.trustLevelSegments as |segment|}}
                <li class={{if segment.filled "--filled"}}></li>
              {{/each}}
            </ol>
          </div>
        </section>
      {{/if}}

      {{#if this.showFeaturedTopic}}
        <section class="user-profile-sidebar__section --featured-topic">
          <h3>{{i18n "user.featured_topic"}}</h3>
          <LinkTo
            class="user-profile-sidebar__featured-topic-link"
            @models={{array
              this.user.featured_topic.slug
              this.user.featured_topic.id
            }}
            @route="topic"
          >{{dReplaceEmoji
              (trustHTML this.user.featured_topic.fancy_title)
            }}</LinkTo>
          <div class="user-profile-sidebar__featured-topic-meta">
            {{#if this.featuredTopicCategory}}
              {{dCategoryLink this.featuredTopicCategory}}
            {{/if}}
            <div
              class="user-profile-sidebar__featured-topic-count"
              title={{this.featuredTopicReplies.label}}
            >
              {{dIcon "comment" aria-label=this.featuredTopicReplies.label}}
              <div aria-hidden="true">{{this.featuredTopicReplies.value}}</div>
            </div>
            <div
              class="user-profile-sidebar__featured-topic-count --likes"
              title={{this.featuredTopicLikes.label}}
            >
              {{dIcon "heart" aria-label=this.featuredTopicLikes.label}}
              <div aria-hidden="true">{{this.featuredTopicLikes.value}}</div>
            </div>
          </div>
        </section>
      {{/if}}

      {{#if this.stats.length}}
        <section class="user-profile-sidebar__section --stats">
          <h3>{{i18n "user.summary.stats"}}</h3>
          <ul>
            {{#each this.stats as |stat|}}
              <li class="user-profile-sidebar__stat stats-{{stat.key}}">
                <div class="user-profile-sidebar__stat-label">
                  {{stat.label}}
                </div>
                <div class="user-profile-sidebar__stat-value">
                  {{#if stat.route}}
                    <LinkTo @route={{stat.route}}>{{stat.value}}</LinkTo>
                  {{else}}
                    <span>{{stat.value}}</span>
                  {{/if}}
                  {{#if stat.qualifier}}
                    <span
                      class="user-profile-sidebar__stat-qualifier"
                    >{{stat.qualifier}}</span>
                  {{/if}}
                </div>
                {{#if stat.help}}
                  <div
                    class="user-profile-sidebar__stat-help"
                  >{{stat.help}}</div>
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

      {{#if this.user.filteredGroups.length}}
        <section class="user-profile-sidebar__section --groups">
          <h3>{{i18n "groups.title" count=this.user.filteredGroups.length}}</h3>
          <ul class="user-profile-sidebar__groups-list">
            {{#each this.shownGroups as |group|}}
              <li>
                <LinkTo
                  class="user-profile-sidebar__group"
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
                  @query={{hash username=this.user.username}}
                  @route="groups"
                >{{i18n
                    "user.profile_sidebar.more_groups"
                    count=this.moreGroupsCount
                  }}</LinkTo>
              </li>
            {{/if}}
          </ul>
        </section>
      {{/if}}
    </aside>
  </template>
}
