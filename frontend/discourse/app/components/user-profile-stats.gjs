import Component from "@glimmer/component";
import { cached } from "@glimmer/tracking";
import { LinkTo } from "@ember/routing";
import { service } from "@ember/service";
import { trustHTML } from "@ember/template";
import PluginOutlet from "discourse/components/plugin-outlet";
import lazyHash from "discourse/helpers/lazy-hash";
import { applyValueTransformer } from "discourse/lib/transformer";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import I18n, { i18n } from "discourse-i18n";

const WEEKS_PER_MONTH = 52 / 12;
const WEEK_IN_MS = 7 * 24 * 60 * 60 * 1000;

export default class UserProfileStats extends Component {
  @service site;

  get user() {
    return this.args.user;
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

  @cached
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
        icon: "calendar-days",
        label: i18n("user.profile_sidebar.visits"),
        value: i18n("user.profile_sidebar.visit_days", {
          count: stats.days_visited,
          formatted_number: format(stats.days_visited),
        }),
        help: hasVisited && this.#visitsValue(visitsPerWeek, format),
      },
      {
        key: "topics-started",
        icon: "file",
        label: i18n("user.profile_sidebar.topics_started"),
        value: format(stats.topic_count),
      },
      {
        key: "replies",
        icon: "reply",
        label: i18n("user.profile_sidebar.replies"),
        value: format(stats.post_count),
        help: this.#repliesPerVisit(stats, format),
      },
      {
        key: "likes-per-post",
        icon: "heart",
        label: i18n("user.profile_sidebar.likes_per_post"),
        value: format(posts > 0 ? stats.likes_received / posts : 0, 1),
        help:
          stats.likes_received > 0 &&
          i18n("user.profile_sidebar.likes_total", {
            count: stats.likes_received,
            formatted_number: format(stats.likes_received),
          }),
      },
    ];

    return applyValueTransformer("user-profile-sidebar-stats", rows, {
      summary: stats,
      user: this.user,
    }).map((stat) => ({ ...stat, style: this.#colorStyle(stat.color) }));
  }

  #colorStyle(color) {
    if (color && CSS.supports("color", color)) {
      return trustHTML(`--stat-color: ${color}`);
    }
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
    {{#if (or this.user.trustLevel this.stats.length)}}
      <section class="user-profile-stats">
        <h3>{{i18n "user.summary.stats"}}</h3>
        <ul class="user-profile-stats__list">
          {{#if this.user.trustLevel}}
            <li
              class="user-profile-stats__stat user-trust-level --tl-{{this.user.trust_level}}"
            >
              <div class="user-profile-stats__header">
                <div class="user-profile-stats__label">
                  {{i18n "user.profile_sidebar.trust_level"}}
                </div>
                <div class="user-profile-stats__icon">
                  {{dIcon "shield-halved"}}
                </div>
              </div>
              <div class="user-profile-stats__value user-trust-level__label">
                {{this.user.trustLevel.name}}
              </div>
              <ol class="user-trust-level__segments">
                {{#each this.trustLevelSegments as |segment|}}
                  <li class={{if segment.filled "--filled"}}></li>
                {{/each}}
              </ol>
              <div class="user-profile-stats__help">
                {{this.trustLevelOf}}
              </div>
            </li>
          {{/if}}
          {{#each this.stats as |stat|}}
            <li
              class="user-profile-stats__stat stats-{{stat.key}}"
              style={{stat.style}}
            >
              <div class="user-profile-stats__header">
                <div class="user-profile-stats__label">{{stat.label}}</div>
                {{#if stat.icon}}
                  <div class="user-profile-stats__icon">
                    {{dIcon stat.icon}}
                  </div>
                {{/if}}
              </div>
              <div class="user-profile-stats__value">
                {{#if stat.model}}
                  <LinkTo
                    @model={{stat.model}}
                    @route={{stat.route}}
                  >{{stat.value}}</LinkTo>
                {{else if stat.route}}
                  <LinkTo @route={{stat.route}}>{{stat.value}}</LinkTo>
                {{else}}
                  <div>{{stat.value}}</div>
                {{/if}}
              </div>
              {{#if stat.help}}
                <div class="user-profile-stats__help">{{stat.help}}</div>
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
  </template>
}
