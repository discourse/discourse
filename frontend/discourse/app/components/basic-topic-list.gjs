import Component from "@glimmer/component";
import { get } from "@ember/object";
import List from "discourse/components/topic-list/list";
import DConditionalLoadingSpinner from "discourse/ui-kit/d-conditional-loading-spinner";
import { i18n } from "discourse-i18n";

export default class BasicTopicList extends Component {
  get topics() {
    const { topicList } = this.args;
    return topicList ? topicList.topics : this.args.topics;
  }

  get loading() {
    const { topicList } = this.args;
    return topicList ? !get(topicList, "loaded") : false;
  }

  get loadingMore() {
    const { topicList } = this.args;
    return topicList ? get(topicList, "loadingMore") : undefined;
  }

  <template>
    <div ...attributes>
      <DConditionalLoadingSpinner @condition={{this.loading}}>
        {{#if this.topics}}
          <List
            @ascending={{@ascending}}
            @bulkSelectHelper={{@bulkSelectHelper}}
            @canBulkSelect={{@canBulkSelect}}
            @changeSort={{@changeSort}}
            @expandExcerpts={{@expandExcerpts}}
            @focusLastVisitedTopic={{@focusLastVisitedTopic}}
            @hiddenColumns={{@hiddenColumns}}
            @hideCategory={{@hideCategory}}
            @listContext={{@listContext}}
            @order={{@order}}
            @showPosters={{@showPosters}}
            @tagsForUser={{@tagsForUser}}
            @topics={{this.topics}}
          />
        {{else}}
          {{#unless this.loadingMore}}
            <div class="alert alert-info">
              {{i18n "choose_topic.none_found"}}
            </div>
          {{/unless}}
        {{/if}}
      </DConditionalLoadingSpinner>
    </div>
  </template>
}
