import Component from "@glimmer/component";
import DSelect from "discourse/ui-kit/select/d-select";
import { i18n } from "discourse-i18n";
import ChannelTitle from "./channel-title/index.gjs";

/**
 * Picks one of the chat channels in `@options` and holds its id. Takes the arguments a form field
 * passes to its recipe.
 */
export default class ChatChannelSelect extends Component {
  get texts() {
    return {
      placeholder: i18n("chat.channel_select.placeholder"),
      ...this.args.texts,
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
      @labelField="displayTitle"
      @noneOption={{@noneOption}}
      @onChange={{@onChange}}
      @options={{@options}}
      @texts={{this.texts}}
      @value={{@value}}
    >
      <:option as |option|>
        <ChannelTitle @channel={{option.record}} />
      </:option>
      <:selection as |option|>
        <ChannelTitle @channel={{option.record}} />
      </:selection>
    </DSelect>
  </template>
}
