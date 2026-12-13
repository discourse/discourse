import type { TOC } from "@ember/component/template-only";
import DBottomSheet from "discourse/float-kit/components/d-bottom-sheet";
import DCard from "discourse/float-kit/components/d-card";
import DSheet from "discourse/float-kit/components/d-sheet";

const Negatives: TOC<{ Args: { onChange: (id: string) => void } }> = <template>
  {{! @glint-expect-error - presentation changes report a boolean }}
  <DCard @onPresentedChange={{@onChange}} @presented={{true}} />

  {{! @glint-expect-error - a view requires a controller from a sheet root }}
  <DSheet.View />

  <DSheet.Root as |sheet|>
    {{! @glint-expect-error - travel must follow a sheet edge }}
    <DSheet.View
      @enteringAnimationSettings={{hash track="diagonal"}}
      @sheet={{sheet}}
    />
  </DSheet.Root>

  {{! @glint-expect-error - expansion takes a boolean }}
  <DBottomSheet @expandable="false" />

  <DSheet.Scroll.Root as |scroll|>
    {{! @glint-expect-error - only x and y are supported scroll axes }}
    <DSheet.Scroll.View @axis="vertical" @controller={{scroll}} />
  </DSheet.Scroll.Root>

  <DCard as |card|>
    {{! @glint-expect-error - bound triggers still validate their actions }}
    <card.Trigger @action="open">Open</card.Trigger>
  </DCard>
</template>;

export default Negatives;
