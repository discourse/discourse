import Component from "@glimmer/component";
import { service } from "@ember/service";
import EmojisList from "discourse/admin/components/admin-config-areas/emojis-list";
import DPageSubheader from "discourse/ui-kit/d-page-subheader";

// Spike: Emoji & reactions › Emoji is today's custom emoji list.
export default class AdminFeatureEmoji extends Component {
  @service adminEmojis;

  <template>
    <DPageSubheader>
      <:actions as |actions|>
        {{#if this.adminEmojis.emojis.length}}
          <actions.Primary @label="admin.emoji.add" @route="adminEmojiNew" />
        {{/if}}
        <actions.Default
          class="admin-emoji__import"
          @label="admin.emoji.import"
          @route="adminEmojiImport"
        />
      </:actions>
    </DPageSubheader>
    <EmojisList />
  </template>
}
