import type { TemplateOnlyComponent } from "@ember/component/template-only";
import mergeSheetAttributes from "../../../modifiers/merge-sheet-attributes.js";

const DSheetSpecialWrapperContent: TemplateOnlyComponent<{
  Element: HTMLDivElement;
  Args: object;
  Blocks: { default: [] };
}> = <template>
  <div ...attributes {{mergeSheetAttributes "scroll-trap-stabilizer"}}>
    {{yield}}
  </div>
</template>;

export default DSheetSpecialWrapperContent;
