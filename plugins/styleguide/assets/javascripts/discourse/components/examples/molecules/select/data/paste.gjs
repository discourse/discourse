import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import DSelect from "discourse/ui-kit/select/d-select";
import { i18n } from "discourse-i18n";
import { BIRDS } from "../../../../../lib/select-fixtures.js";

/** Splits pasted text on commas, semicolons and new lines, and keeps the birds it names. */
function parseBirds(text) {
  const names = text
    .split(/[,;\n]+/)
    .map((name) => name.trim().toLowerCase())
    .filter(Boolean);
  const birds = BIRDS.filter(
    (bird) =>
      names.includes(bird.label.toLowerCase()) || names.includes(bird.slug)
  );
  // A paste that names no bird is left to the browser, so it lands in the search as typed.
  return birds.length ? birds : null;
}

export default class PasteSelectExample extends Component {
  @tracked value = ["robin"];

  @action
  onChange(value) {
    this.value = value;
  }

  <template>
    <DSelect
      @identifier="sg-paste"
      @labelField="label"
      @multiple={{true}}
      @onChange={{this.onChange}}
      @options={{BIRDS}}
      @parsePaste={{parseBirds}}
      @texts={{hash
        placeholder=(i18n
          "styleguide.sections.select.placeholders.choose_birds"
        )
      }}
      @value={{this.value}}
      @valueField="slug"
    />
  </template>
}
