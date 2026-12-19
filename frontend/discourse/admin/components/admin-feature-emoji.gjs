import EmojisList from "discourse/admin/components/admin-config-areas/emojis-list";
import DPageSubheader from "discourse/ui-kit/d-page-subheader";
import { i18n } from "discourse-i18n";

// Spike: Emoji & reactions › Emoji is today's custom emoji list.
const AdminFeatureEmoji = <template>
  <DPageSubheader @titleLabel={{i18n "admin.config.emoji.title"}}>
    <:actions as |actions|>
      <actions.Primary @label="admin.emoji.add" @route="adminEmojiNew" />
      <actions.Default
        class="admin-emoji__import"
        @label="admin.emoji.import"
        @route="adminEmojiImport"
      />
    </:actions>
  </DPageSubheader>
  <EmojisList />
</template>;

export default AdminFeatureEmoji;
