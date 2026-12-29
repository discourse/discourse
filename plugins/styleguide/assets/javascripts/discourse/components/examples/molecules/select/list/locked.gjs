import DSelectList from "discourse/ui-kit/select/d-select-list";
import { i18n } from "discourse-i18n";
import { DISCIPLINES } from "../../../../../lib/select-fixtures.js";

const HELD = [2, 12];

const ListLockedExample = <template>
  <DSelectList
    @disabled={{true}}
    @identifier="sg-list-disabled"
    @labelField="name"
    @options={{DISCIPLINES}}
    @texts={{hash
      ariaLabel=(i18n "styleguide.sections.select.list_disabled_label")
      searchPlaceholder=(i18n
        "styleguide.sections.select.placeholders.search_disciplines"
      )
    }}
    @value={{HELD}}
  />
</template>;

export default ListLockedExample;
