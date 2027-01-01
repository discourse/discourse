import DBottomSheet from "discourse/ui-kit/d-bottom-sheet";
import DTextField from "discourse/ui-kit/d-text-field";
import { i18n } from "discourse-i18n";

const scrollItems = Array.from({ length: 100 }, (_, i) => i + 1);

const ExpandableExample = <template>
  <DBottomSheet @expandable={{true}} as |sheet|>
    <sheet.Trigger>
      {{i18n "styleguide.sections.sheets.open_expandable"}}
    </sheet.Trigger>
    <sheet.Content
      aria-label={{i18n "styleguide.sections.sheets.expandable"}}
      as |content|
    >
      <DTextField
        aria-label={{i18n "styleguide.sections.sheets.expand_input"}}
        class="bottom-sheet__input"
        @placeholder={{i18n "styleguide.sections.sheets.expand_input"}}
        {{on "focus" content.expand}}
      />

      <content.ScrollArea>
        <ul>
          {{#each scrollItems as |item|}}
            <li>
              {{i18n "styleguide.sections.sheets.item" number=item}}
            </li>
          {{/each}}
        </ul>
      </content.ScrollArea>
    </sheet.Content>
  </DBottomSheet>
</template>;

export default ExpandableExample;
