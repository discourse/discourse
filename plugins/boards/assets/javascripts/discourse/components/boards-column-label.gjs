import dIcon from "discourse/ui-kit/helpers/d-icon";
import { columnColorVariable } from "../lib/boards-column-helpers.js";

// A column's name outside its board, after its icon (or the board icon) in the
// column color.
const BoardsColumnLabel = <template>
  <span
    class="discourse-boards-column-label"
    style={{columnColorVariable @color}}
    ...attributes
  >
    <span aria-hidden="true" class="discourse-boards-column-label__status">
      {{dIcon (or @icon "table-columns")}}
    </span>
    <span class="discourse-boards-column-label__title">{{@title}}</span>
  </span>
</template>;

export default BoardsColumnLabel;
