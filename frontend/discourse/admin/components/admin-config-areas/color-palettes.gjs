import { trustHTML } from "@ember/template";
import ColorPaletteListItem from "discourse/admin/components/color-palette-list-item";
import PluginOutlet from "discourse/components/plugin-outlet";
import lazyHash from "discourse/helpers/lazy-hash";
import getUrl from "discourse/lib/get-url";
import DFilterControls from "discourse/ui-kit/d-filter-controls";
import DPageSubheader from "discourse/ui-kit/d-page-subheader";
import { i18n } from "discourse-i18n";

const FILTER_MINIMUM = 8;

// The color palettes list. `@palettes` holds the palettes, the default theme
// and their actions; the new-button outlet gets it as `controller`.
const ColorPalettes = <template>
  <DPageSubheader
    @descriptionLabel={{i18n "admin.config.color_palettes.header_description"}}
    @learnMoreUrl="https://meta.discourse.org/t/allow-users-to-select-new-color-palettes/60857"
    @titleLabel={{i18n "admin.config.color_palettes.title"}}
  >
    <:actions as |actions|>
      <PluginOutlet
        @name="admin-customize-colors-new-button"
        @outletArgs={{lazyHash actions=actions controller=@palettes}}
      >
        <actions.Primary
          class="create-new-palette"
          @action={{@palettes.newColorScheme}}
          @icon="plus"
          @label={{if
            @palettes.siteSettings.admin_new_navigation
            "admin.customize.colors.add"
            "admin.customize.new"
          }}
        />
      </PluginOutlet>
    </:actions>
  </DPageSubheader>

  {{#if @palettes.preferencesWarningMessage}}
    <p class="color-palette__warning">
      {{#if @palettes.preferencesWarningMessage.usingNonDefaultTheme}}
        {{trustHTML
          (i18n
            "admin.customize.colors.non_default_theme_warning"
            themeName=@palettes.preferencesWarningMessage.themeName
            link=(getUrl "/my/preferences/interface")
          )
        }}
      {{else}}
        {{trustHTML
          (i18n
            "admin.customize.colors.custom_schemes_warning"
            colorModes=@palettes.preferencesWarningMessage.colorModes
            link=(getUrl "/my/preferences/interface")
          )
        }}
      {{/if}}
    </p>
  {{/if}}

  <DFilterControls
    @array={{@palettes.displayedPalettes}}
    @dropdownFilterQueryParam="type"
    @dropdownOptions={{@palettes.dropdownOptions}}
    @inputPlaceholder={{i18n
      "admin.customize.colors.filters.search_placeholder"
    }}
    @minItemsForFilter={{FILTER_MINIMUM}}
    @noResultsMessage={{i18n "admin.customize.colors.filters.no_results"}}
    @searchableProps={{@palettes.searchableProps}}
    @textFilterQueryParam="filter"
  >
    <:content as |schemes|>
      <ul class="color-palette__list">
        {{#each schemes as |scheme|}}
          <ColorPaletteListItem
            @defaultTheme={{@palettes.defaultTheme}}
            @deleteColorScheme={{@palettes.deleteColorScheme}}
            @isDefaultThemeDarkColorScheme={{@palettes.isDefaultThemeDarkColorScheme}}
            @isDefaultThemeLightColorScheme={{@palettes.isDefaultThemeLightColorScheme}}
            @scheme={{scheme}}
            @setAsDefaultThemePalette={{@palettes.setAsDefaultThemePalette}}
            @toggleUserSelectable={{@palettes.toggleUserSelectable}}
          />
        {{/each}}
      </ul>
    </:content>
  </DFilterControls>
</template>;

export default ColorPalettes;
