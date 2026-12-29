import DBottomSheet from "discourse/ui-kit/d-bottom-sheet";
import DButton from "discourse/ui-kit/d-button";

const Example = <template>
  <DBottomSheet @expandable={{true}} as |sheet|>
    <sheet.Trigger>Open</sheet.Trigger>
    <sheet.Content aria-label="Items" as |content|>
      {{#if content.expand}}
        <DButton @action={{content.expand}}>Expand</DButton>
      {{/if}}
      <content.ScrollArea>Items</content.ScrollArea>
      <content.Trigger @action="dismiss">Close</content.Trigger>
    </sheet.Content>
  </DBottomSheet>

  {{! @glint-expect-error - expansion takes a boolean }}
  <DBottomSheet @expandable="false" as |sheet|>
    <sheet.Trigger>Open</sheet.Trigger>
  </DBottomSheet>
</template>;

export default Example;
