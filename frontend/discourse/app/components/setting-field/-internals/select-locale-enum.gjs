import Component from "@glimmer/component";
import { hash } from "@ember/helper";
import { service } from "@ember/service";
import DSelectLocale from "discourse/ui-kit/select/recipes/locales/d-select-locale";

/**
 * Picks a locale enum setting's value from the site's locales, taking the same arguments as
 * `SelectEnum`. Only the setting's choices are offered; `@offersNone` adds a none option and
 * `@clearable` a clear button, both reporting `null`.
 */
export default class SelectLocaleEnum extends Component {
  @service siteSettings;

  get locales() {
    const offered = new Set(
      this.args.choices.map((choice) => String(choice.value))
    );
    return this.siteSettings.available_locales.filter(({ value }) =>
      offered.has(value)
    );
  }

  <template>
    <DSelectLocale
      class="select-enum"
      @clearMode={{if @clearable "button"}}
      @disabled={{@disabled}}
      @locales={{this.locales}}
      @noneOption={{@offersNone}}
      @onChange={{@onChange}}
      @texts={{hash ariaLabel=@ariaLabel}}
      @value={{@value}}
    />
  </template>
}
