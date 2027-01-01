import DCard from "discourse/ui-kit/d-card";
import { i18n } from "discourse-i18n";

const CardExample = <template>
  <DCard as |card|>
    <card.Trigger>
      {{i18n "styleguide.sections.sheets.open_card"}}
    </card.Trigger>
    <card.Content as |content|>
      <content.Title>{{i18n "styleguide.sections.sheets.card"}}</content.Title>
      <content.Description>{{i18n
          "styleguide.sections.sheets.card_content"
        }}</content.Description>
      <content.Trigger @action="dismiss">
        {{i18n "close"}}
      </content.Trigger>
    </card.Content>
  </DCard>
</template>;

export default CardExample;
