import DBottomSheet from "discourse/ui-kit/d-bottom-sheet";
import { i18n } from "discourse-i18n";

const BottomExample = <template>
  <DBottomSheet as |sheet|>
    <sheet.Trigger>
      {{i18n "styleguide.sections.sheets.open_bottom"}}
    </sheet.Trigger>
    <sheet.Content as |content|>
      <content.Title>{{i18n
          "styleguide.sections.sheets.bottom"
        }}</content.Title>
      <content.Description>{{i18n
          "styleguide.sections.sheets.bottom_content"
        }}</content.Description>
      <content.Trigger @action="dismiss">
        {{i18n "close"}}
      </content.Trigger>
    </sheet.Content>
  </DBottomSheet>
</template>;

export default BottomExample;
