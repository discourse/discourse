import Component from "@glimmer/component";
import { service } from "@ember/service";
import EmojisList from "discourse/admin/components/admin-config-areas/emojis-list";
import DPageSubheader from "discourse/ui-kit/d-page-subheader";
import { i18n } from "discourse-i18n";

/**
 * Today's custom emoji list (/admin/config/emoji) in the Emoji feature tab,
 * above the tab's settings.
 */
export default class AdminFeatureEmoji extends Component {
  @service adminEmojis;

  willDestroy() {
    super.willDestroy(...arguments);
    this.adminEmojis.cancelSelecting();
  }

  <template>
    <DPageSubheader
      @descriptionLabel={{i18n "admin.config.emoji.header_description"}}
      @titleLabel={{i18n "admin.config.emoji.title"}}
    >
      <:actions as |actions|>
        <actions.Default
          class="admin-emoji__import"
          @label="admin.emoji.import"
          @route="adminEmojiImport"
        />
        {{#if this.adminEmojis.emojis.length}}
          <actions.Primary
            class="admin-emoji__add"
            @label="admin.emoji.add"
            @route="adminEmojiNew"
          />
        {{/if}}
      </:actions>
    </DPageSubheader>
    <EmojisList />
  </template>
}
