import { classNames } from "@ember-decorators/component";
import ComboBoxComponent from "discourse/select-kit/components/combo-box";
import { pluginApiIdentifiers } from "discourse/select-kit/components/select-kit";
import SttModelChooserRow from "./stt-model-chooser-row.gjs";

@classNames("live-stt-model-chooser")
@pluginApiIdentifiers(["live-stt-model-chooser"])
export default class SttModelChooser extends ComboBoxComponent {
  modifyComponentForRow() {
    return SttModelChooserRow;
  }
}
