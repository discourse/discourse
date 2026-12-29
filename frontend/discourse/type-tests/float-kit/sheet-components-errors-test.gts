import DSheet from "discourse/float-kit/components/d-sheet";

const Negatives = <template>
  {{! @glint-expect-error - a view requires a controller from a sheet root }}
  <DSheet.View />

  <DSheet.Root as |sheet|>
    {{! @glint-expect-error - travel must follow a sheet edge }}
    <DSheet.View
      @enteringAnimationSettings={{hash track="diagonal"}}
      @sheet={{sheet}}
    />
  </DSheet.Root>

  <DSheet.Scroll.Root as |scroll|>
    {{! @glint-expect-error - only x and y are supported scroll axes }}
    <DSheet.Scroll.View @axis="vertical" @controller={{scroll}} />
  </DSheet.Scroll.Root>
</template>;

export default Negatives;
