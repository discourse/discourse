import Component from "@glimmer/component";
import { i18n } from "discourse-i18n";
import GamificationScore from "../../components/gamification-score.gjs";

export default class GamificationScoreConnector extends Component {
  static shouldRender(_, { siteSettings }) {
    return !siteSettings.user_profile_redesign;
  }

  <template>
    {{#if @model.gamification_score}}
      <div>
        <dt>
          {{i18n "gamification.score"}}
        </dt>
        <dd>
          <GamificationScore @model={{@model}} />
        </dd>
      </div>
    {{/if}}
  </template>
}
