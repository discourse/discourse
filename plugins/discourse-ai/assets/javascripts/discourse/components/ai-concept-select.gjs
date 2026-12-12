import Component from "@glimmer/component";
import { ajax } from "discourse/lib/ajax";
import { bind } from "discourse/lib/decorators";
import DSelect from "discourse/ui-kit/select/d-select";
import { i18n } from "discourse-i18n";

/**
 * Picks one of the concepts that aren't retired and holds its id. Takes the arguments a form field
 * passes to its recipe, plus `@excludeId` and the held concept in `@selectedConcept`.
 */
export default class AiConceptSelect extends Component {
  get texts() {
    return {
      searchPlaceholder: i18n("discourse_ai.concepts.chooser_placeholder"),
      ...this.args.texts,
    };
  }

  @bind
  async load(filter, { page, limit }) {
    const { ai_concepts, meta } = await ajax(
      "/admin/plugins/discourse-ai/ai-concepts.json",
      {
        data: {
          status: "non_retired",
          order: "name",
          per_page: limit,
          page,
          filter: filter || undefined,
        },
      }
    );

    return {
      options: ai_concepts.filter(({ id }) => id !== this.args.excludeId),
      hasMore: meta.has_more,
    };
  }

  <template>
    <DSelect
      ...attributes
      @ariaLabelledBy={{@ariaLabelledBy}}
      @ariaRequired={{@ariaRequired}}
      @clearMode={{@clearMode}}
      @describedBy={{@describedBy}}
      @disabled={{@disabled}}
      @id={{@id}}
      @invalid={{@invalid}}
      @load={{this.load}}
      @noneOption={{@noneOption}}
      @onChange={{@onChange}}
      @texts={{this.texts}}
      @value={{@value}}
      @valueRecords={{@selectedConcept}}
    />
  </template>
}
