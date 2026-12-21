import Component from "@glimmer/component";
import { trustHTML } from "@ember/template";
import { block } from "discourse/blocks";
import BlockFrame, {
  frameArgs,
  frameIconArg,
} from "discourse/blocks/block-frame";
import type { BlockDataComponent } from "discourse/blocks/types";
import { URL_PATTERN } from "discourse/lib/blocks";
import { VALID_TOPIC_LIST_FILTERS } from "discourse/lib/blocks/-internals/fetch-topic-list";
import { topicListDataSource } from "discourse/lib/blocks/-internals/sources/topic-list";
import getURL from "discourse/lib/get-url";
import dAgeWithTooltip from "discourse/ui-kit/helpers/d-age-with-tooltip";
import dCategoryLink from "discourse/ui-kit/helpers/d-category-link";
import dConcatClass from "discourse/ui-kit/helpers/d-concat-class";
import { i18n } from "discourse-i18n";

/**
 * A single topic yielded by the data boundary — a live Discourse topic model,
 * projected to the fields the compact card renders.
 */
interface FeaturedTopic {
  lastUnreadUrl?: string;
  fancyTitle?: string;
  category?: unknown;
  bumpedAt?: unknown;
}

interface FeaturedTopicsSignature {
  Args: {
    title?: string;
    filter?: string;
    count?: number;
    categoryId?: number;
    tag?: string;
    linkLabel?: string;
    linkHref?: string;
    frameStyle?: string;
    icon?: string;
    /**
     * Injected by the framework: the data-region boundary, already curried
     * with this block's resolved topic list.
     */
    Data: BlockDataComponent<FeaturedTopic[]>;
  };
}

/**
 * Compact card-style topic list intended for sidebar surfaces (e.g.
 * "Hot topics", "Trending now"). Declares its data through the block `data`
 * hook, so the resolved list arrives as `@data` and the block stays a pure
 * renderer. Renders each topic as title + category badge + relative age — no
 * posters, view counts, or excerpts. For full table-style lists with
 * view/activity columns, use the `recent-topics` block instead.
 */
@block("featured-topics", {
  thumbnail: () => import("discourse/blocks/thumbnails/featured-topics"),
  displayName: "Topic highlights",
  icon: "fire",
  category: "community",
  description: "Compact sidebar list of trending or recent topics.",
  args: {
    title: {
      type: "string",
      default: "Hot topics",
      ui: {
        label: i18n("blocks.builtin.featured_topics.title"),
      },
    },
    ...frameIconArg({ defaultIcon: "fire" }),
    filter: {
      type: "string",
      default: "hot",
      enum: VALID_TOPIC_LIST_FILTERS,
      ui: {
        control: "select",
        label: i18n("blocks.builtin.featured_topics.filter"),
      },
    },
    count: {
      type: "number",
      default: 5,
      integer: true,
      min: 1,
      max: 10,
      ui: {
        control: "number",
        label: i18n("blocks.builtin.featured_topics.count"),
      },
    },
    categoryId: {
      type: "number",
      ui: {
        control: "category-select",
        label: i18n("blocks.builtin.featured_topics.category_id"),
      },
    },
    tag: {
      type: "string",
      ui: {
        control: "tag-select",
        label: i18n("blocks.builtin.featured_topics.tag"),
      },
    },
    linkLabel: {
      type: "string",
      ui: {
        label: i18n("blocks.builtin.featured_topics.link_label"),
        placeholder: i18n("blocks.frame.show_all"),
      },
    },
    linkHref: {
      type: "string",
      pattern: URL_PATTERN,
      ui: {
        control: "url",
        label: i18n("blocks.builtin.featured_topics.link_href"),
        placeholder: getURL("/hot"),
      },
    },
    ...frameArgs(),
  },
  constraints: {
    allOrNone: ["linkLabel", "linkHref"],
  },
  data: {
    source: topicListDataSource,
    request: (args: {
      filter?: string;
      categoryId?: number;
      tag?: string;
      count?: number;
    }) => ({
      kind: "topic-list",
      filter: args.filter ?? "hot",
      categoryId: args.categoryId,
      tag: args.tag,
      count: args.count ?? 5,
    }),
    skeleton: (args: { count?: number }) => ({
      variant: "rect",
      count: args.count ?? 5,
    }),
  },
})
export default class FeaturedTopics extends Component<FeaturedTopicsSignature> {
  <template>
    <BlockFrame
      @frameStyle={{@frameStyle}}
      @icon={{@icon}}
      @linkHref={{@linkHref}}
      @linkLabel={{@linkLabel}}
      @title={{@title}}
      as |frame|
    >
      <div
        class={{dConcatClass
          "d-block-featured-topics"
          (unless frame.isPlain "d-block-frame__content")
        }}
      >
        {{! Chrome: the title renders from args, so it stays visible while the
            list loads. Only the data region below is wrapped in the boundary. }}
        {{#if (and frame.isPlain @title)}}
          <h3 class="d-block-featured-topics__title">{{@title}}</h3>
        {{/if}}

        <@Data>
          <:content as |topics|>
            <ul class="d-block-featured-topics__list d-block-frame__rows">
              {{#each topics as |topic|}}
                <li class="d-block-featured-topics__item d-block-frame__row">
                  <a
                    class="d-block-featured-topics__topic-link"
                    href={{topic.lastUnreadUrl}}
                  >{{trustHTML topic.fancyTitle}}</a>
                  <div class="d-block-featured-topics__meta">
                    {{#if topic.category}}
                      {{dCategoryLink topic.category}}
                    {{/if}}
                    <span class="d-block-featured-topics__age">{{dAgeWithTooltip
                        topic.bumpedAt
                      }}</span>
                  </div>
                </li>
              {{/each}}
            </ul>

            {{#if (and frame.isPlain @linkHref)}}
              <div class="d-block-featured-topics__footer">
                <a class="d-block-featured-topics__all-link" href={{@linkHref}}>
                  {{@linkLabel}}
                </a>
              </div>
            {{/if}}
          </:content>
          <:empty>
            <div class="d-block-featured-topics__empty">
              {{i18n "topics.none.latest"}}
            </div>
          </:empty>
        </@Data>
      </div>
    </BlockFrame>
  </template>
}
