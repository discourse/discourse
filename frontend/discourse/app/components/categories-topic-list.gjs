import { concat } from "@ember/helper";
import PluginOutlet from "discourse/components/plugin-outlet";
import LatestTopicListItem from "discourse/components/topic-list/latest-topic-list-item";
import getUrl from "discourse/lib/get-url";
import { i18n } from "discourse-i18n";

// Exists so plugins can use it
const CategoriesTopicList = <template>
  <div ...attributes>
    <div aria-level="2" class="table-heading" role="heading">
      {{i18n (concat "filters." @filter ".title")}}
      <PluginOutlet @name="categories-topics-table-heading" />
    </div>

    {{#if @topics}}
      {{#each @topics as |t|}}
        <LatestTopicListItem @topic={{t}} />
      {{/each}}

      <div class="more-topics">
        <a
          class="btn btn-default pull-right"
          href={{getUrl (concat "/" @filter)}}
        >{{i18n "more"}}</a>
      </div>
    {{else}}
      <div class="no-topics">
        <h3>{{i18n (concat "topics.none." @filter)}}</h3>
      </div>
    {{/if}}
  </div>
</template>;

export default CategoriesTopicList;
