import Component from "@glimmer/component";
import { LinkTo } from "@ember/routing";
import { service } from "@ember/service";
import { trustHTML } from "@ember/template";
import PluginOutlet from "discourse/components/plugin-outlet";
import lazyHash from "discourse/helpers/lazy-hash";
import Category from "discourse/models/category";
import DHtmlWithLinks from "discourse/ui-kit/d-html-with-links";
import dAgeWithTooltip from "discourse/ui-kit/helpers/d-age-with-tooltip";
import dCategoryLink from "discourse/ui-kit/helpers/d-category-link";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import dReplaceEmoji from "discourse/ui-kit/helpers/d-replace-emoji";
import I18n, { i18n } from "discourse-i18n";

export default class UserProfileAbout extends Component {
  @service currentUser;
  @service siteSettings;

  get user() {
    return this.args.user;
  }

  get showBio() {
    return (
      this.user.bio_cooked &&
      ((!this.user.suspended && !this.user.silenced) || this.currentUser?.staff)
    );
  }

  get showFeaturedTopic() {
    return (
      this.user.featured_topic &&
      this.siteSettings.allow_featured_topic_on_user_profiles
    );
  }

  get showDetails() {
    return (
      this.user.location ||
      this.user.created_at ||
      this.user.last_seen_at ||
      this.user.website_name ||
      this.args.publicUserFields?.length
    );
  }

  get hasContent() {
    return this.showBio || this.showFeaturedTopic || this.showDetails;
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

  <template>
    {{#if this.hasContent}}
      <section class="user-profile-about">
        <h3>{{i18n "user.bio"}}</h3>

        <PluginOutlet
          @connectorTagName="div"
          @name="before-user-profile-bio"
          @outletArgs={{lazyHash
            model=this.user
            publicUserFields=@publicUserFields
          }}
        />

        {{#if this.showBio}}
          <DHtmlWithLinks class="user-profile-about__bio">
            {{trustHTML this.user.bio_cooked}}
          </DHtmlWithLinks>
        {{/if}}

        {{#if this.showFeaturedTopic}}
          <div class="user-profile-about__featured-topic">
            <div
              class="user-profile-about__featured-topic-icon"
              title={{i18n "user.featured_topic"}}
            >
              {{dIcon "book" aria-label=(i18n "user.featured_topic")}}
            </div>
            <LinkTo
              class="user-profile-about__featured-topic-link"
              @models={{array
                this.user.featured_topic.slug
                this.user.featured_topic.id
              }}
              @route="topic"
            >{{dReplaceEmoji
                (trustHTML this.user.featured_topic.fancy_title)
              }}</LinkTo>
            {{#if this.featuredTopicCategory}}
              {{dCategoryLink this.featuredTopicCategory}}
            {{/if}}
            <div
              class="user-profile-about__featured-topic-count"
              title={{this.featuredTopicReplies.label}}
            >
              {{dIcon "comment" aria-label=this.featuredTopicReplies.label}}
              <div aria-hidden="true">{{this.featuredTopicReplies.value}}</div>
            </div>
            <div
              class="user-profile-about__featured-topic-count --likes"
              title={{this.featuredTopicLikes.label}}
            >
              {{dIcon "heart" aria-label=this.featuredTopicLikes.label}}
              <div aria-hidden="true">{{this.featuredTopicLikes.value}}</div>
            </div>
          </div>
        {{/if}}

        {{#if this.showDetails}}
          <ul class="user-profile-about__details">
            {{#if this.user.location}}
              <li>
                {{dIcon "location-dot"}}
                <div>{{this.user.location}}</div>
              </li>
            {{/if}}
            {{#if this.user.created_at}}
              <li>
                {{dIcon "calendar-days"}}
                <div>
                  {{i18n "user.created"}}
                  {{dAgeWithTooltip this.user.created_at format="medium"}}
                </div>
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
                {{dIcon "link"}}
                {{#if this.user.isBasic}}
                  <div title={{this.user.website}}>
                    {{this.user.website_name}}
                  </div>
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
            <PluginOutlet
              @connectorTagName="li"
              @name="user-location-and-website"
              @outletArgs={{lazyHash model=this.user}}
            />
            {{#each @publicUserFields as |userField|}}
              <li
                class="user-profile-about__field
                  {{userField.field.dasherized_name}}"
              >
                <dl>
                  <dt>{{userField.field.name}}</dt>
                  <dd>
                    {{#each userField.value as |value|}}
                      <div>
                        {{#if userField.field.searchable}}
                          <LinkTo
                            @query={{hash name=value}}
                            @route="users"
                          >{{value}}</LinkTo>
                        {{else}}
                          {{value}}
                        {{/if}}
                      </div>
                    {{else}}
                      <div>{{userField.value}}</div>
                    {{/each}}
                  </dd>
                </dl>
              </li>
            {{/each}}
            {{#if @publicUserFields.length}}
              <PluginOutlet
                @connectorTagName="li"
                @name="user-profile-public-fields"
                @outletArgs={{lazyHash
                  publicUserFields=@publicUserFields
                  model=this.user
                }}
              />
            {{/if}}
          </ul>
        {{/if}}

        <PluginOutlet
          @connectorTagName="div"
          @name="user-profile-secondary"
          @outletArgs={{lazyHash model=this.user}}
        />
      </section>
    {{/if}}
  </template>
}
