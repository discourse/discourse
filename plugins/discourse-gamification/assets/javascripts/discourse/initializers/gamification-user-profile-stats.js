import { withPluginApi } from "discourse/lib/plugin-api";
import I18n, { i18n } from "discourse-i18n";

export default {
  name: "gamification-user-profile-stats",

  initialize(container) {
    const site = container.lookup("service:site");

    withPluginApi((api) => {
      api.registerValueTransformer(
        "user-profile-sidebar-stats",
        ({ value, context: { user } }) => {
          if (!user.gamification_score || !user.gamification_position) {
            return value;
          }

          const leaderboardId = site.default_gamification_leaderboard_id;

          return [
            ...value,
            {
              key: "gamification-score",
              icon: "award",
              color: "var(--gold)",
              label: i18n("gamification.score"),
              value: I18n.toNumber(user.gamification_score, { precision: 0 }),
              help: i18n("gamification.profile_rank", {
                position: I18n.toNumber(user.gamification_position, {
                  precision: 0,
                }),
              }),
              route: leaderboardId && "gamificationLeaderboard.byName",
              model: leaderboardId,
            },
          ];
        }
      );
    });
  },
};
