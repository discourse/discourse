import mergeSheetAttributes from "../../../modifiers/merge-sheet-attributes.js";

const DSheetSpecialWrapperContent = <template>
  <div ...attributes {{mergeSheetAttributes "scroll-trap-stabilizer"}}>
    {{yield}}
  </div>
</template>;

export default DSheetSpecialWrapperContent;
