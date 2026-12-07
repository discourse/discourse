import Controller, { inject as controller } from "@ember/controller";
import { computed, set } from "@ember/object";
import moment from "moment";
import { duration } from "discourse/lib/formatter";
import I18n, { i18n } from "discourse-i18n";

// should be kept in sync with 'UserSummary::MAX_BADGES'
const MAX_BADGES = 6;
const MAX_FEATURED_FAVORITE_BADGES = 2;
const BADGE_SLOTS_WITH_FAVORITES = 4;
const BADGE_SLOTS_WITHOUT_FAVORITES = 6;

export default class UserSummaryController extends Controller {
  @controller("user") userController;

  @computed("userController.model")
  get user() {
    return this.userController?.model;
  }

  set user(value) {
    set(this, "userController.model", value);
  }

  @computed("model.badges.length")
  get moreBadges() {
    return this.model?.badges?.length >= MAX_BADGES;
  }

  @computed("model.badges.[]")
  get favoriteBadges() {
    return (this.model?.badges ?? [])
      .filter((badge) => badge.is_favorite)
      .slice(0, MAX_FEATURED_FAVORITE_BADGES)
      .map((badge) => ({ badge, earned: this.#earnedLabel(badge) }));
  }

  @computed("model.badges.[]", "user.badge_count")
  get otherBadges() {
    const favorites = this.favoriteBadges.map(({ badge }) => badge);
    const others = (this.model?.badges ?? []).filter(
      (badge) => !favorites.includes(badge)
    );
    const slots = favorites.length
      ? BADGE_SLOTS_WITH_FAVORITES
      : BADGE_SLOTS_WITHOUT_FAVORITES;
    const hasMore =
      (this.user?.badge_count ?? 0) > favorites.length + others.length ||
      others.length > slots;

    return others.slice(0, hasMore ? slots - 1 : slots);
  }

  @computed("favoriteBadges", "otherBadges", "user.badge_count")
  get moreBadgesCount() {
    return Math.max(
      (this.user?.badge_count ?? 0) -
        this.favoriteBadges.length -
        this.otherBadges.length,
      0
    );
  }

  @computed("model.time_read")
  get timeRead() {
    return duration(this.model?.time_read, { format: "tiny" });
  }

  @computed("model.time_read")
  get timeReadMedium() {
    return duration(this.model?.time_read, { format: "medium" });
  }

  @computed("model.time_read", "model.recent_time_read")
  get showRecentTimeRead() {
    return (
      this.model?.time_read !== this.model?.recent_time_read &&
      this.model?.recent_time_read !== 0
    );
  }

  @computed("model.recent_time_read")
  get recentTimeRead() {
    return this.model?.recent_time_read > 0
      ? duration(this.model?.recent_time_read, { format: "tiny" })
      : null;
  }

  @computed("model.recent_time_read")
  get recentTimeReadMedium() {
    return this.model?.recent_time_read > 0
      ? duration(this.model?.recent_time_read, { format: "medium" })
      : null;
  }

  #earnedLabel(badge) {
    if (!badge.granted_at) {
      return;
    }

    if (badge.count > 1) {
      return {
        times: i18n("user.profile_badges.earned_times", {
          count: badge.count,
          number: I18n.toNumber(badge.count, { precision: 0 }),
        }),
        date: i18n("user.profile_badges.last_earned_on", {
          date: moment(badge.granted_at).format(
            i18n("dates.full_with_year_no_time")
          ),
        }),
      };
    }

    return {
      date: i18n("user.profile_badges.earned_on", {
        date: moment(badge.granted_at).format(i18n("dates.timeline_date")),
      }),
    };
  }
}
