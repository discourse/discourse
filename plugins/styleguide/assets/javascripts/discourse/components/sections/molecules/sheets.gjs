import { i18n } from "discourse-i18n";
import StyleguideExample from "discourse/plugins/styleguide/discourse/components/styleguide-example";
import BottomExample from "../../examples/molecules/sheets/bottom.gjs";
import bottomSource from "../../examples/molecules/sheets/bottom?source=file";
import CardExample from "../../examples/molecules/sheets/card.gjs";
import cardSource from "../../examples/molecules/sheets/card?source=file";
import ControlledExample from "../../examples/molecules/sheets/controlled.gjs";
import controlledSource from "../../examples/molecules/sheets/controlled?source=file";
import ExpandableExample from "../../examples/molecules/sheets/expandable.gjs";
import expandableSource from "../../examples/molecules/sheets/expandable?source=file";
import StacksExample from "../../examples/molecules/sheets/stacks.gjs";
import stacksSource from "../../examples/molecules/sheets/stacks?source=file";
import ToastExample from "../../examples/molecules/sheets/toast.gjs";
import toastSource from "../../examples/molecules/sheets/toast?source=file";

const Sheets = <template>
  <StyleguideExample
    @code={{bottomSource}}
    @description={{i18n "styleguide.sections.sheets.bottom_description"}}
    @kind="component"
    @title={{i18n "styleguide.sections.sheets.bottom"}}
    @tryThis={{i18n "styleguide.sections.sheets.bottom_try_this"}}
  >
    <BottomExample />
  </StyleguideExample>

  <StyleguideExample
    @code={{controlledSource}}
    @description={{i18n "styleguide.sections.sheets.controlled_description"}}
    @kind="component"
    @title={{i18n "styleguide.sections.sheets.controlled"}}
    @tryThis={{i18n "styleguide.sections.sheets.controlled_try_this"}}
  >
    <ControlledExample />
  </StyleguideExample>

  <StyleguideExample
    @code={{expandableSource}}
    @description={{i18n "styleguide.sections.sheets.expandable_description"}}
    @kind="component"
    @title={{i18n "styleguide.sections.sheets.expandable"}}
    @tryThis={{i18n "styleguide.sections.sheets.expandable_try_this"}}
  >
    <ExpandableExample />
  </StyleguideExample>

  <StyleguideExample
    @code={{cardSource}}
    @description={{i18n "styleguide.sections.sheets.card_description"}}
    @kind="component"
    @title={{i18n "styleguide.sections.sheets.card"}}
    @tryThis={{i18n "styleguide.sections.sheets.card_try_this"}}
  >
    <CardExample />
  </StyleguideExample>

  <StyleguideExample
    @code={{toastSource}}
    @description={{i18n "styleguide.sections.sheets.toast_description"}}
    @kind="service"
    @title={{i18n "styleguide.sections.sheets.toast"}}
    @tryThis={{i18n "styleguide.sections.sheets.toast_try_this"}}
  >
    <ToastExample />
  </StyleguideExample>

  <StyleguideExample
    @code={{stacksSource}}
    @description={{i18n "styleguide.sections.sheets.stacks_description"}}
    @kind="component"
    @title={{i18n "styleguide.sections.sheets.stacks"}}
    @tryThis={{i18n "styleguide.sections.sheets.stacks_try_this"}}
  >
    <StacksExample />
  </StyleguideExample>
</template>;

export default Sheets;
