import { hash } from "@ember/helper";
import { on } from "@ember/modifier";
import DFilterInput from "discourse/ui-kit/d-filter-input";
import DToggleSwitch from "discourse/ui-kit/d-toggle-switch";
import DSelect from "discourse/ui-kit/select/d-select";

/** Which bundles the analyzer lists. */
const SCOPES = [
  { id: "all", name: "Core and plugins" },
  { id: "core", name: "Core only" },
  { id: "plugins", name: "Plugins only" },
];

export default <template>
  <div class="ba-toolbar">
    <DFilterInput
      placeholder={{@placeholder}}
      @filterAction={{@onFilter}}
      @icons={{hash left="magnifying-glass"}}
      @value={{@filter}}
    />
    <DSelect
      @clearMode="never"
      @onChange={{@onScope}}
      @options={{SCOPES}}
      @texts={{hash ariaLabel="Scope"}}
      @value={{@scope}}
      @variant="static"
    />
    <DToggleSwitch
      @state={{@view.onlyLoaded}}
      @translatedLabel="Only show loaded chunks"
      {{on "click" @view.toggle}}
    />
  </div>
</template>
