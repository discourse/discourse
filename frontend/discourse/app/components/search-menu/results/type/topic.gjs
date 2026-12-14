import Component from "@glimmer/component";
import { service } from "discourse/lib/service";
import { trustHTML } from "@ember/template";
import PluginOutlet from "discourse/components/plugin-outlet";
import HighlightedSearch from "discourse/components/search-menu/highlighted-search";
import Blurb from "discourse/components/search-menu/results/blurb";
import TopicStatus from "discourse/components/topic-status";
import lazyHash from "discourse/helpers/lazy-hash";
import dCategoryLink from "discourse/ui-kit/helpers/d-category-link";
import dDiscourseTags from "discourse/ui-kit/helpers/d-discourse-tags";
import dReplaceEmoji from "discourse/ui-kit/helpers/d-replace-emoji";
import SiteSettingsService from "discourse/services/site-settings";

const MaybeAnchor = <template>
  {{#if @href}}
    <a href={{@href}}>{{yield}}</a>
  {{else}}
    {{yield}}
  {{/if}}
</template>;

export default class Results extends Component {
  @service(() => SiteSettingsService) siteSettings;

  get shouldShowPrivateMessageIcon() {
    // Only show PM icon if this is a PM AND we're not in a PM-only search
    return this.args.result.topic.isPrivateMessage && !this.args.isPMOnly;
  }

  get useHeadline() {
    return (
      this.siteSettings.use_pg_headlines_for_excerpt &&
      this.args.result.topic_title_headline
    );
  }

  <template>
    <span class="topic">
      <span class="first-line">
        <TopicStatus
          @context="topic-view-title"
          @disableActions={{true}}
          @showPrivateMessageIcon={{this.shouldShowPrivateMessageIcon}}
          @topic={{@result.topic}}
        />
        <span class="topic-title" data-topic-id={{@result.topic.id}}>
          <MaybeAnchor @href={{if @withTopicUrl @result.url}}>
            {{#if this.useHeadline}}
              {{dReplaceEmoji (trustHTML @result.topic_title_headline)}}
            {{else}}
              <HighlightedSearch @string={{@result.topic.fancyTitle}} />
            {{/if}}
          </MaybeAnchor>
          <PluginOutlet
            @name="search-menu-results-topic-title-suffix"
            @outletArgs={{lazyHash topic=@result.topic}}
          />
        </span>
      </span>
      <span class="second-line">
        {{dCategoryLink
          @result.topic.category
          link=(if @withTopicUrl true false)
        }}
        {{#if this.siteSettings.tagging_enabled}}
          <PluginOutlet
            @name="search-menu-results-topic-tags-wrapper"
            @outletArgs={{lazyHash topic=@result.topic tags=@result.topic.tags}}
          >
            {{dDiscourseTags @result.topic tagName="span"}}
          </PluginOutlet>
        {{/if}}
      </span>
    </span>
    <Blurb @result={{@result}} />
  </template>
}
