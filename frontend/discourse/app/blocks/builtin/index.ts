/**
 * Built-in blocks registry.
 *
 * This module lists all built-in block components provided by Discourse.
 * These blocks are registered at runtime by the `freeze-block-registry`
 * initializer, which imports from this file and calls `api.registerBlock()`
 * for each exported block.
 *
 * ## Adding a New Built-in Block
 *
 * 1. Create the block component in `app/blocks/builtin/` with the `@block` decorator:
 *
 * ```javascript
 * import Component from "@glimmer/component";
 * import { block } from "discourse/blocks";
 *
 * @block("my-block")
 * export default class MyBlock extends Component {
 *   // ...
 * }
 * ```
 *
 * 2. Add an export to this file:
 *
 * ```javascript
 * export { default as MyBlock } from "discourse/blocks/builtin/my-block";
 * ```
 *
 * The initializer automatically picks up any new exports and registers them.
 */
export { default as BlockHead } from "./block-head.gts";
export { default as BlockGroup } from "./block-group.gts";
export { default as Heading } from "./heading.gts";
export { default as Paragraph } from "./paragraph.gts";
export { default as Image } from "./image.gts";
export { default as ButtonLink } from "./button-link.gts";
export { default as NewTopicButton } from "./new-topic-button.gts";
export { default as Layout } from "./layout.gts";
export { LayoutMergedCell } from "./layout.gts";
export { default as Spacer } from "./spacer.gts";
export { default as Divider } from "./divider.gts";
export { default as Callout } from "./callout.gts";
export { default as CtaBanner } from "./cta-banner.gts";
export { default as WelcomeBanner } from "./welcome-banner.gts";
export { default as CategoryBanner } from "./category-banner.gts";
export { default as FeaturedCategories } from "./featured-categories.gts";
export { default as FeaturedBadges } from "./featured-badges.gts";
export { default as RecentTopics } from "./recent-topics.gts";
export { default as FeaturedTopics } from "./featured-topics.gts";
export { default as TopicCard } from "./topic-card.gts";
export { default as Section } from "./section.gts";
export { default as Card } from "./card.gts";
export { default as LinkList } from "./link-list.gts";
export { default as Stats } from "./stats.gts";
export { default as List } from "./list.gts";
export { default as Carousel } from "./carousel.gts";
export { default as Tabs } from "./tabs.gts";
export { default as Accordion } from "./accordion.gts";
export { default as AccordionItem } from "./accordion-item.gts";
export { default as Table } from "./table.gts";
export { default as Icon } from "./icon.gts";
export { default as Quote } from "./quote.gts";
export { default as Video } from "./video.gts";
export { default as Embed } from "./embed.gts";
export { default as FeaturedTags } from "./featured-tags.gts";
export { default as FeaturedUsers } from "./featured-users.gts";
export { default as TagBanner } from "./tag-banner.gts";
