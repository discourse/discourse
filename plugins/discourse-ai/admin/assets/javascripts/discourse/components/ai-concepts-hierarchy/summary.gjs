import { fn } from "@ember/helper";
import { on } from "@ember/modifier";
import { trustHTML } from "@ember/template";
import DStatTiles from "discourse/ui-kit/d-stat-tiles";
import dConcatClass from "discourse/ui-kit/helpers/d-concat-class";
import { i18n } from "discourse-i18n";

const barStyle = (percent) => trustHTML(`block-size: ${Number(percent)}%`);

const Summary = <template>
  <div class="ai-concepts-summary">
    <DStatTiles class="ai-concepts-summary__tiles" as |tiles|>
      <tiles.Tile
        @label={{i18n "discourse_ai.concepts.hierarchy.summary.concepts"}}
        @tooltip={{i18n
          "discourse_ai.concepts.hierarchy.summary.concepts_tooltip"
          active=@stats.activeCount
          candidate=@stats.candidateCount
        }}
        @value={{@stats.total}}
      />
      <tiles.Tile
        @label={{i18n "discourse_ai.concepts.hierarchy.summary.trees"}}
        @tooltip={{i18n
          "discourse_ai.concepts.hierarchy.summary.trees_tooltip"
          standalone=@stats.standaloneCount
        }}
        @value={{@stats.treeCount}}
      />
      <tiles.Tile
        @label={{i18n "discourse_ai.concepts.hierarchy.summary.deepest_level"}}
        @tooltip={{i18n
          "discourse_ai.concepts.hierarchy.summary.deepest_level_tooltip"
          average=@stats.averageLevel
        }}
        @value={{@stats.deepestLevel}}
      />
      <tiles.Tile
        @label={{i18n "discourse_ai.concepts.hierarchy.summary.too_deep"}}
        @tooltip={{i18n
          "discourse_ai.concepts.hierarchy.summary.too_deep_tooltip"
        }}
        @value={{@stats.deepCount}}
      />
      <tiles.Tile
        @label={{i18n "discourse_ai.concepts.hierarchy.summary.inversions"}}
        @tooltip={{i18n
          "discourse_ai.concepts.hierarchy.summary.inversions_tooltip"
        }}
        @value={{@stats.inversionCount}}
      />
    </DStatTiles>

    <div
      aria-label={{i18n "discourse_ai.concepts.hierarchy.summary.levels_label"}}
      class="ai-concepts-summary__levels"
      role="group"
    >
      {{#each @stats.levels as |level|}}
        <button
          aria-pressed={{if (eq @levelFilter level.depth) "true" "false"}}
          class={{dConcatClass
            "ai-concepts-summary__level"
            (if level.isDeep "--deep")
          }}
          data-level={{level.level}}
          title={{i18n
            "discourse_ai.concepts.hierarchy.summary.level_title"
            level=level.level
            count=level.count
          }}
          type="button"
          {{on "click" (fn @onToggleLevel level.depth)}}
        >
          <span class="ai-concepts-summary__level-count">{{level.count}}</span>
          <span class="ai-concepts-summary__level-track">
            <span
              class="ai-concepts-summary__level-bar"
              style={{barStyle level.percent}}
            ></span>
          </span>
          <span class="ai-concepts-summary__level-name">
            {{i18n
              "discourse_ai.concepts.hierarchy.level_short"
              level=level.level
            }}
          </span>
        </button>
      {{/each}}
    </div>
  </div>
</template>;

export default Summary;
