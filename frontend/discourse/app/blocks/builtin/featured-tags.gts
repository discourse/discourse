import Component from "@glimmer/component";
import type Owner from "@ember/owner";
import { block, defineBlockDataSource } from "discourse/blocks";
import BlockFrame, {
  frameArgs,
  frameIconArg,
} from "discourse/blocks/block-frame";
import type { BlockDataComponent } from "discourse/blocks/types";
import {
  fetchTags,
  VALID_TAG_SORTS,
} from "discourse/lib/blocks/-internals/fetch-tags";
import getURL from "discourse/lib/get-url";
import type Store from "discourse/services/store";
import dConcatClass from "discourse/ui-kit/helpers/d-concat-class";
import dDiscourseTag from "discourse/ui-kit/helpers/d-discourse-tag";
import { i18n } from "discourse-i18n";

const featuredTagsDataSource = defineBlockDataSource({
  resolve: (
    descriptor: { count: number; sort: string },
    { owner }: { owner: Owner }
  ) =>
    fetchTags({
      store: owner.lookup("service:store") as Store,
      count: descriptor.count,
      sort: descriptor.sort,
    }),
});

/** A single tag row yielded by the data boundary. */
interface FeaturedTag {
  name?: string;
}

interface FeaturedTagsSignature {
  Args: {
    title?: string;
    count?: number;
    sort?: string;
    frameStyle?: string;
    icon?: string;
    linkLabel?: string;
    linkHref?: string;
    /**
     * Injected by the framework: the data-region boundary, already curried
     * with this block's resolved tags.
     */
    Data: BlockDataComponent<FeaturedTag[]>;
  };
}

/**
 * A list of tags — popular or alphabetical. Declares its data through the
 * block `data` hook, so the resolved tags arrive as `@data` and the block
 * stays a pure renderer.
 */
@block("featured-tags", {
  thumbnail: () => import("discourse/blocks/thumbnails/featured-tags"),
  displayName: "Featured tags",
  icon: "tag",
  category: "community",
  description: "A list of popular or alphabetical tags.",
  args: {
    title: {
      type: "string",
      default: "Tags",
      ui: { label: i18n("blocks.builtin.featured_tags.title") },
    },
    ...frameIconArg({ defaultIcon: "tag" }),
    count: {
      type: "number",
      default: 10,
      integer: true,
      min: 1,
      max: 30,
      ui: {
        control: "number",
        label: i18n("blocks.builtin.featured_tags.count"),
      },
    },
    sort: {
      type: "string",
      default: "popular",
      enum: VALID_TAG_SORTS,
      ui: {
        control: "select",
        label: i18n("blocks.builtin.featured_tags.sort"),
      },
    },
    ...frameArgs({ withLink: true, linkHrefPlaceholder: getURL("/tags") }),
  },
  data: {
    source: featuredTagsDataSource,
    request: (args: { count?: number; sort?: string }) => ({
      kind: "tag-list",
      count: args.count ?? 10,
      sort: args.sort ?? "popular",
    }),
    skeleton: (args: { count?: number }) => ({
      variant: "text",
      count: args.count ?? 10,
    }),
  },
})
export default class FeaturedTags extends Component<FeaturedTagsSignature> {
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
          "d-block-featured-tags"
          (unless frame.isPlain "d-block-frame__content")
        }}
      >
        {{#if (and frame.isPlain @title)}}
          <h3 class="d-block-featured-tags__title">{{@title}}</h3>
        {{/if}}

        <@Data>
          <:content as |tags|>
            <div class="d-block-featured-tags__list">
              {{#each tags as |tag|}}
                {{dDiscourseTag tag.name}}
              {{/each}}
            </div>
          </:content>
          <:empty>
            <div class="d-block-featured-tags__empty">
              {{i18n "blocks.builtin.featured_tags.empty"}}
            </div>
          </:empty>
        </@Data>
      </div>
    </BlockFrame>
  </template>
}
