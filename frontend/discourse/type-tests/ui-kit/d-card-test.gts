import type { TOC } from "@ember/component/template-only";
import DCard from "discourse/ui-kit/d-card";

const Example: TOC<{
  Args: {
    onChange: (presented: boolean) => void;
    invalidChange: (id: string) => void;
  };
}> = <template>
  <DCard @onPresentedChange={{@onChange}} @presented={{true}} as |card|>
    <card.Trigger>Open</card.Trigger>
    <card.Content class="preview" as |content|>
      <content.Title>Preview</content.Title>
      <content.Description>Review the changes</content.Description>
      <content.Trigger @action="dismiss">Close</content.Trigger>
    </card.Content>
  </DCard>

  {{! @glint-expect-error - presentation changes report a boolean }}
  <DCard @onPresentedChange={{@invalidChange}} @presented={{true}} as |card|>
    {{! @glint-expect-error - bound triggers still validate their actions }}
    <card.Trigger @action="open">Open</card.Trigger>
  </DCard>
</template>;

export default Example;
