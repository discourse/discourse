import Component from "@glimmer/component";
import PeriodChooserControl from "discourse/select-kit/components/period-chooser";
import DSelectPeriod from "discourse/ui-kit/select/recipes/periods/d-select-period";
import StyleguideSelectPair from "../../../../styleguide-select-pair.gjs";
import { comparisonControl, DemoSelection } from "./support.js";

const PeriodChooser = comparisonControl(PeriodChooserControl);

export default class PeriodChooserPair extends Component {
  legacy = new DemoSelection("monthly");
  current = new DemoSelection("monthly");

  <template>
    <StyleguideSelectPair
      @legacyName="PeriodChooser"
      @legacyValue={{this.legacy.value}}
      @name="DSelectPeriod"
      @value={{this.current.value}}
    >
      <:legacy>
        <PeriodChooser
          @action={{this.legacy.update}}
          @fullDay={{false}}
          @period={{this.legacy.value}}
        />
      </:legacy>
      <:current>
        <DSelectPeriod
          @onChange={{this.current.update}}
          @value={{this.current.value}}
        />
      </:current>
    </StyleguideSelectPair>
  </template>
}
