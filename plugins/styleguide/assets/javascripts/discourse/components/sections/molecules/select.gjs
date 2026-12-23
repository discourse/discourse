import Component from "@glimmer/component";
import { i18n } from "discourse-i18n";
import CaretSelectExample from "../../examples/molecules/select/appearance/caret.gjs";
import caretSelectSource from "../../examples/molecules/select/appearance/caret?source=file";
import EventsSelectExample from "../../examples/molecules/select/appearance/events.gjs";
import eventsSelectSource from "../../examples/molecules/select/appearance/events?source=file";
import FixedIconSelectExample from "../../examples/molecules/select/appearance/fixed-icon.gjs";
import fixedIconSelectSource from "../../examples/molecules/select/appearance/fixed-icon?source=file";
import IconOnlySelectExample from "../../examples/molecules/select/appearance/icon-only.gjs";
import iconOnlySelectSource from "../../examples/molecules/select/appearance/icon-only?source=file";
import PlacementSelectExample from "../../examples/molecules/select/appearance/placement.gjs";
import placementSelectSource from "../../examples/molecules/select/appearance/placement?source=file";
import ValueIconSelectExample from "../../examples/molecules/select/appearance/value-icon.gjs";
import valueIconSelectSource from "../../examples/molecules/select/appearance/value-icon?source=file";
import WidthsSelectExample from "../../examples/molecules/select/appearance/widths.gjs";
import widthsSelectSource from "../../examples/molecules/select/appearance/widths?source=file";
import CursorPagedSelectExample from "../../examples/molecules/select/data/cursor-paged.gjs";
import cursorPagedSelectSource from "../../examples/molecules/select/data/cursor-paged?source=file";
import DebounceSelectExample from "../../examples/molecules/select/data/debounce.gjs";
import debounceSelectSource from "../../examples/molecules/select/data/debounce?source=file";
import FormFieldSelectExample from "../../examples/molecules/select/data/form-field.gjs";
import formFieldSelectSource from "../../examples/molecules/select/data/form-field?source=file";
import FormKitSelectExample from "../../examples/molecules/select/data/form-kit.gjs";
import formKitSelectSource from "../../examples/molecules/select/data/form-kit?source=file";
import MinimumCharactersSelectExample from "../../examples/molecules/select/data/minimum-characters.gjs";
import minimumCharactersSelectSource from "../../examples/molecules/select/data/minimum-characters?source=file";
import PagedSelectExample from "../../examples/molecules/select/data/paged.gjs";
import pagedSelectSource from "../../examples/molecules/select/data/paged?source=file";
import PasteSelectExample from "../../examples/molecules/select/data/paste.gjs";
import pasteSelectSource from "../../examples/molecules/select/data/paste?source=file";
import LargeCategoryListSelectExample from "../../examples/molecules/select/limits/large-category-list.gjs";
import largeCategoryListSelectSource from "../../examples/molecules/select/limits/large-category-list?source=file";
import LargeListSelectExample from "../../examples/molecules/select/limits/large-list.gjs";
import largeListSelectSource from "../../examples/molecules/select/limits/large-list?source=file";
import ListHeaderFooterExample from "../../examples/molecules/select/list/header-footer.gjs";
import listHeaderFooterSource from "../../examples/molecules/select/list/header-footer?source=file";
import ListHideSelectedExample from "../../examples/molecules/select/list/hide-selected.gjs";
import listHideSelectedSource from "../../examples/molecules/select/list/hide-selected?source=file";
import ListLoadingExample from "../../examples/molecules/select/list/loading.gjs";
import listLoadingSource from "../../examples/molecules/select/list/loading?source=file";
import ListLockedExample from "../../examples/molecules/select/list/locked.gjs";
import listLockedSource from "../../examples/molecules/select/list/locked?source=file";
import ListPaginatedExample from "../../examples/molecules/select/list/paginated.gjs";
import listPaginatedSource from "../../examples/molecules/select/list/paginated?source=file";
import ListPanelExample from "../../examples/molecules/select/list/panel.gjs";
import listPanelSource from "../../examples/molecules/select/list/panel?source=file";
import SingleListSelectExample from "../../examples/molecules/select/list/single.gjs";
import singleListSelectSource from "../../examples/molecules/select/list/single?source=file";
import ClearableSelectExample from "../../examples/molecules/select/selection/clearable.gjs";
import clearableSelectSource from "../../examples/molecules/select/selection/clearable?source=file";
import ClearableMultipleSelectExample from "../../examples/molecules/select/selection/clearable-multiple.gjs";
import clearableMultipleSelectSource from "../../examples/molecules/select/selection/clearable-multiple?source=file";
import DisabledSelectExample from "../../examples/molecules/select/selection/disabled.gjs";
import disabledSelectSource from "../../examples/molecules/select/selection/disabled?source=file";
import LockedGroupsSelectExample from "../../examples/molecules/select/selection/locked-groups.gjs";
import lockedGroupsSelectSource from "../../examples/molecules/select/selection/locked-groups?source=file";
import LockedValuesSelectExample from "../../examples/molecules/select/selection/locked-values.gjs";
import lockedValuesSelectSource from "../../examples/molecules/select/selection/locked-values?source=file";
import LockedValuesStripSelectExample from "../../examples/molecules/select/selection/locked-values-strip.gjs";
import lockedValuesStripSelectSource from "../../examples/molecules/select/selection/locked-values-strip?source=file";
import MaximumSelectExample from "../../examples/molecules/select/selection/maximum.gjs";
import maximumSelectSource from "../../examples/molecules/select/selection/maximum?source=file";
import MinimumSelectExample from "../../examples/molecules/select/selection/minimum.gjs";
import minimumSelectSource from "../../examples/molecules/select/selection/minimum?source=file";
import NoneSelectExample from "../../examples/molecules/select/selection/none.gjs";
import noneSelectSource from "../../examples/molecules/select/selection/none?source=file";
import PanelChipsSelectExample from "../../examples/molecules/select/selection/panel-chips.gjs";
import panelChipsSelectSource from "../../examples/molecules/select/selection/panel-chips?source=file";
import PickEventsSelectExample from "../../examples/molecules/select/selection/pick-events.gjs";
import pickEventsSelectSource from "../../examples/molecules/select/selection/pick-events?source=file";
import StaticToggleListSelectExample from "../../examples/molecules/select/selection/static-toggle-list.gjs";
import staticToggleListSelectSource from "../../examples/molecules/select/selection/static-toggle-list?source=file";
import ToggleListSelectExample from "../../examples/molecules/select/selection/toggle-list.gjs";
import toggleListSelectSource from "../../examples/molecules/select/selection/toggle-list?source=file";
import DefaultSelectExample from "../../examples/molecules/select/start/default.gjs";
import defaultSelectSource from "../../examples/molecules/select/start/default?source=file";
import ListSelectStartExample from "../../examples/molecules/select/start/list.gjs";
import listSelectStartSource from "../../examples/molecules/select/start/list?source=file";
import MultipleSelectExample from "../../examples/molecules/select/start/multiple.gjs";
import multipleSelectSource from "../../examples/molecules/select/start/multiple?source=file";
import StaticSelectExample from "../../examples/molecules/select/start/static.gjs";
import staticSelectSource from "../../examples/molecules/select/start/static?source=file";
import AsyncButtonSelectExample from "../../examples/molecules/select/states/async-button.gjs";
import asyncButtonSelectSource from "../../examples/molecules/select/states/async-button?source=file";
import AsyncUpdateSelectExample from "../../examples/molecules/select/states/async-update.gjs";
import asyncUpdateSelectSource from "../../examples/molecules/select/states/async-update?source=file";
import EmptySelectExample from "../../examples/molecules/select/states/empty.gjs";
import emptySelectSource from "../../examples/molecules/select/states/empty?source=file";
import ErrorSelectExample from "../../examples/molecules/select/states/error.gjs";
import errorSelectSource from "../../examples/molecules/select/states/error?source=file";
import ReloadSelectExample from "../../examples/molecules/select/states/reload.gjs";
import reloadSelectSource from "../../examples/molecules/select/states/reload?source=file";
import StyleguideExample from "../../styleguide-example.gjs";
import StyleguideGroups from "../../styleguide-groups.gjs";
import StyleguideSubnav from "../../styleguide-subnav.gjs";
import SelectComparison from "./select-comparison.gjs";
import SelectContent from "./select-content.gjs";
import SelectExtensions from "./select-extensions.gjs";
import SelectHero from "./select-hero.gjs";
import SelectKeyboard from "./select-keyboard.gjs";
import SelectRecipes from "./select-recipes.gjs";
import SelectShowcases from "./select-showcases.gjs";

const GROUPS = [
  "start",
  "data",
  "appearance",
  "content",
  "selection",
  "keyboard",
  "list",
  "extensions",
  "showcases",
];

/** The `group` values that open a top-level tab instead of a Guide group. */
const VIEWS = ["recipes", "migrating"];

export default class Select extends Component {
  /**
   * The open top-level tab. Every `group` value other than a view's id belongs to the Guide.
   *
   * @returns {string} "guide", "recipes" or "migrating".
   */
  get view() {
    return VIEWS.includes(this.args.group) ? this.args.group : "guide";
  }

  /**
   * The top-level tabs. They share the `group` query param with the Guide's own groups, so
   * the Guide tab links to its first group and stays active for all of them.
   *
   * @returns {Array<{id: string, title: string}>}
   */
  get views() {
    return [
      { id: GROUPS[0], title: i18n("styleguide.sections.select.views.guide") },
      ...VIEWS.map((id) => ({
        id,
        title: i18n(`styleguide.sections.select.views.${id}`),
      })),
    ];
  }

  /**
   * The id of the active top-level tab, as `StyleguideSubnav` compares it.
   *
   * @returns {string}
   */
  get activeViewId() {
    return this.view === "guide" ? GROUPS[0] : this.view;
  }

  get groups() {
    return GROUPS.map((id) => ({
      id,
      title: i18n(`styleguide.sections.select.groups.${id}.title`),
      description: i18n(`styleguide.sections.select.groups.${id}.description`),
    }));
  }

  <template>
    <p class="section-description">
      {{i18n "styleguide.sections.select.description"}}
    </p>

    <StyleguideSubnav
      class="--views"
      @activeId={{this.activeViewId}}
      @ariaLabel={{i18n "styleguide.sections.select.views.aria_label"}}
      @groups={{this.views}}
      @section={{@section}}
    />

    {{#if (eq this.view "recipes")}}
      <SelectRecipes />
    {{else if (eq this.view "migrating")}}
      <SelectComparison />
    {{else}}
      <SelectHero />

      <StyleguideGroups
        @active={{@group}}
        @ariaLabel={{i18n "styleguide.sections.select.groups.aria_label"}}
        @groups={{this.groups}}
        @section={{@section}}
        as |Group|
      >
        <Group @id="start">
          <StyleguideExample
            @code={{defaultSelectSource}}
            @description={{i18n
              "styleguide.sections.select.default_description"
            }}
            @title={{i18n "styleguide.sections.select.default_example"}}
            @tryThis={{i18n "styleguide.sections.select.default_try_this"}}
          >
            <div class="select-examples__control"><DefaultSelectExample /></div>
          </StyleguideExample>
          <StyleguideExample
            @code={{staticSelectSource}}
            @description={{i18n
              "styleguide.sections.select.static_description"
            }}
            @title={{i18n "styleguide.sections.select.static_example"}}
            @tryThis={{i18n "styleguide.sections.select.static_try_this"}}
          >
            <div class="select-examples__control"><StaticSelectExample /></div>
          </StyleguideExample>
          <StyleguideExample
            @code={{multipleSelectSource}}
            @description={{i18n "styleguide.sections.select.multi_description"}}
            @title={{i18n "styleguide.sections.select.multi_example"}}
            @tryThis={{i18n "styleguide.sections.select.multi_try_this"}}
          >
            <div class="select-examples__control"><MultipleSelectExample
              /></div>
          </StyleguideExample>
          <StyleguideExample
            @code={{listSelectStartSource}}
            @description={{i18n
              "styleguide.sections.select.list_start_description"
            }}
            @title={{i18n "styleguide.sections.select.list_start_example"}}
            @tryThis={{i18n "styleguide.sections.select.list_start_try_this"}}
          >
            <div class="select-examples__control"><ListSelectStartExample
              /></div>
          </StyleguideExample>
        </Group>

        <Group @id="data">
          <StyleguideExample
            @code={{minimumCharactersSelectSource}}
            @description={{i18n
              "styleguide.sections.select.min_chars_description"
            }}
            @title={{i18n "styleguide.sections.select.min_chars_example"}}
            @tryThis={{i18n "styleguide.sections.select.min_chars_try_this"}}
          >
            <div class="select-examples__control">
              <MinimumCharactersSelectExample />
            </div>
          </StyleguideExample>
          <StyleguideExample
            @code={{debounceSelectSource}}
            @description={{i18n
              "styleguide.sections.select.debounce_description"
            }}
            @title={{i18n "styleguide.sections.select.debounce_example"}}
            @tryThis={{i18n "styleguide.sections.select.debounce_try_this"}}
          >
            <div class="select-examples__control">
              <DebounceSelectExample />
            </div>
          </StyleguideExample>
          <StyleguideExample
            @code={{pagedSelectSource}}
            @description={{i18n "styleguide.sections.select.paged_description"}}
            @title={{i18n "styleguide.sections.select.paged_example"}}
            @tryThis={{i18n "styleguide.sections.select.paged_try_this"}}
          >
            <:default>
              <div class="select-examples__control"><PagedSelectExample /></div>
            </:default>
            <:note>
              {{~i18n "styleguide.sections.select.paged_note"~}}
            </:note>
          </StyleguideExample>
          <StyleguideExample
            @code={{cursorPagedSelectSource}}
            @description={{i18n
              "styleguide.sections.select.paged_cursor_description"
            }}
            @title={{i18n "styleguide.sections.select.paged_cursor_example"}}
            @tryThis={{i18n "styleguide.sections.select.paged_cursor_try_this"}}
          >
            <:default>
              <div class="select-examples__control">
                <CursorPagedSelectExample />
              </div>
            </:default>
            <:note>
              {{~i18n "styleguide.sections.select.paged_cursor_note"~}}
            </:note>
          </StyleguideExample>
          <StyleguideExample
            @code={{formFieldSelectSource}}
            @description={{i18n
              "styleguide.sections.select.form_field_description"
            }}
            @title={{i18n "styleguide.sections.select.form_field_example"}}
            @tryThis={{i18n "styleguide.sections.select.form_field_try_this"}}
          >
            <div class="select-examples__control" data-test-select-form>
              <FormFieldSelectExample />
            </div>
          </StyleguideExample>
          <StyleguideExample
            @code={{formKitSelectSource}}
            @description={{i18n
              "styleguide.sections.select.form_kit_description"
            }}
            @title={{i18n "styleguide.sections.select.form_kit_example"}}
            @tryThis={{i18n "styleguide.sections.select.form_kit_try_this"}}
          >
            <div class="select-examples__control"><FormKitSelectExample /></div>
          </StyleguideExample>
          <StyleguideExample
            @code={{pasteSelectSource}}
            @description={{i18n "styleguide.sections.select.paste_description"}}
            @title={{i18n "styleguide.sections.select.paste_example"}}
            @tryThis={{i18n "styleguide.sections.select.paste_try_this"}}
          >
            <div class="select-examples__control"><PasteSelectExample /></div>
          </StyleguideExample>
          <StyleguideExample
            class="--wide"
            @code={{asyncUpdateSelectSource}}
            @description={{i18n
              "styleguide.sections.select.async_update_description"
            }}
            @title={{i18n "styleguide.sections.select.async_update_example"}}
            @tryThis={{i18n "styleguide.sections.select.async_update_try_this"}}
          >
            <AsyncUpdateSelectExample />
          </StyleguideExample>
          <StyleguideExample
            class="--wide"
            @code={{reloadSelectSource}}
            @description={{i18n
              "styleguide.sections.select.reload_description"
            }}
            @title={{i18n "styleguide.sections.select.reload_example"}}
            @tryThis={{i18n "styleguide.sections.select.reload_try_this"}}
          >
            <div class="select-examples__pair">
              <div class="select-examples__pair-item">
                <p class="select-examples__pair-label">
                  {{i18n "styleguide.sections.select.reload_fast_label"}}
                </p>
                <ReloadSelectExample
                  @identifier="sg-reload-fast"
                  @speed="fast"
                />
              </div>
              <div class="select-examples__pair-item">
                <p class="select-examples__pair-label">
                  {{i18n "styleguide.sections.select.reload_slow_label"}}
                </p>
                <ReloadSelectExample
                  @identifier="sg-reload-slow"
                  @speed="slow"
                />
              </div>
            </div>
          </StyleguideExample>
          <StyleguideExample
            @code={{asyncButtonSelectSource}}
            @description={{i18n
              "styleguide.sections.select.async_button_description"
            }}
            @title={{i18n "styleguide.sections.select.async_button_example"}}
            @tryThis={{i18n "styleguide.sections.select.async_button_try_this"}}
          >
            <div class="select-examples__control">
              <AsyncButtonSelectExample />
            </div>
          </StyleguideExample>
          <StyleguideExample
            @code={{emptySelectSource}}
            @description={{i18n "styleguide.sections.select.empty_description"}}
            @title={{i18n "styleguide.sections.select.empty_example"}}
            @tryThis={{i18n "styleguide.sections.select.empty_try_this"}}
          >
            <div class="select-examples__control"><EmptySelectExample /></div>
          </StyleguideExample>
          <StyleguideExample
            @code={{errorSelectSource}}
            @description={{i18n "styleguide.sections.select.error_description"}}
            @title={{i18n "styleguide.sections.select.error_example"}}
            @tryThis={{i18n "styleguide.sections.select.error_try_this"}}
          >
            <div class="select-examples__control"><ErrorSelectExample /></div>
          </StyleguideExample>
          <StyleguideExample
            @code={{largeListSelectSource}}
            @description={{i18n
              "styleguide.sections.select.large_list_description"
            }}
            @title={{i18n "styleguide.sections.select.large_list_example"}}
            @tryThis={{i18n "styleguide.sections.select.large_list_try_this"}}
          >
            <:default>
              <div class="select-examples__control">
                <LargeListSelectExample />
              </div>
            </:default>
            <:note>
              {{~i18n "styleguide.sections.select.large_list_note"~}}
            </:note>
          </StyleguideExample>
          <StyleguideExample
            @code={{largeCategoryListSelectSource}}
            @description={{i18n
              "styleguide.sections.select.large_category_list_description"
            }}
            @title={{i18n
              "styleguide.sections.select.large_category_list_example"
            }}
            @tryThis={{i18n
              "styleguide.sections.select.large_category_list_try_this"
            }}
          >
            <:default>
              <div class="select-examples__control">
                <LargeCategoryListSelectExample />
              </div>
            </:default>
            <:note>
              {{~i18n "styleguide.sections.select.large_category_list_note"~}}
            </:note>
          </StyleguideExample>
        </Group>

        <Group @id="appearance">
          <StyleguideExample
            @code={{fixedIconSelectSource}}
            @description={{i18n "styleguide.sections.select.icon_description"}}
            @title={{i18n "styleguide.sections.select.icon_example"}}
            @tryThis={{i18n "styleguide.sections.select.icon_try_this"}}
          >
            <div class="select-examples__control"><FixedIconSelectExample
              /></div>
          </StyleguideExample>
          <StyleguideExample
            @code={{valueIconSelectSource}}
            @description={{i18n
              "styleguide.sections.select.icon_follows_description"
            }}
            @title={{i18n "styleguide.sections.select.icon_follows_example"}}
            @tryThis={{i18n "styleguide.sections.select.icon_follows_try_this"}}
          >
            <div class="select-examples__control"><ValueIconSelectExample
              /></div>
          </StyleguideExample>
          <StyleguideExample
            @code={{iconOnlySelectSource}}
            @description={{i18n
              "styleguide.sections.select.icon_only_description"
            }}
            @title={{i18n "styleguide.sections.select.icon_only_example"}}
            @tryThis={{i18n "styleguide.sections.select.icon_only_try_this"}}
          >
            <div class="select-examples__control"><IconOnlySelectExample
              /></div>
          </StyleguideExample>
          <StyleguideExample
            @code={{caretSelectSource}}
            @description={{i18n "styleguide.sections.select.caret_description"}}
            @title={{i18n "styleguide.sections.select.caret_example"}}
            @tryThis={{i18n "styleguide.sections.select.caret_try_this"}}
          >
            <div class="select-examples__control"><CaretSelectExample /></div>
          </StyleguideExample>
          <StyleguideExample
            @code={{placementSelectSource}}
            @description={{i18n
              "styleguide.sections.select.placement_description"
            }}
            @title={{i18n "styleguide.sections.select.placement_example"}}
            @tryThis={{i18n "styleguide.sections.select.placement_try_this"}}
          >
            <div class="select-examples__control"><PlacementSelectExample
              /></div>
          </StyleguideExample>
          <StyleguideExample
            @code={{eventsSelectSource}}
            @description={{i18n
              "styleguide.sections.select.events_description"
            }}
            @title={{i18n "styleguide.sections.select.events_example"}}
            @tryThis={{i18n "styleguide.sections.select.events_try_this"}}
          >
            <div class="select-examples__control">
              <EventsSelectExample />
            </div>
          </StyleguideExample>
          <StyleguideExample
            @code={{widthsSelectSource}}
            @description={{i18n
              "styleguide.sections.select.widths_description"
            }}
            @title={{i18n "styleguide.sections.select.widths_example"}}
            @tryThis={{i18n "styleguide.sections.select.widths_try_this"}}
          >
            <div class="select-examples__control"><WidthsSelectExample /></div>
          </StyleguideExample>
        </Group>

        <Group @id="content"><SelectContent /></Group>

        <Group @id="selection">
          <StyleguideExample
            @code={{maximumSelectSource}}
            @description={{i18n
              "styleguide.sections.select.maximum_description"
            }}
            @title={{i18n "styleguide.sections.select.maximum_example"}}
            @tryThis={{i18n "styleguide.sections.select.maximum_try_this"}}
          >
            <div class="select-examples__control"><MaximumSelectExample /></div>
          </StyleguideExample>
          <StyleguideExample
            @code={{toggleListSelectSource}}
            @description={{i18n
              "styleguide.sections.select.toggle_description"
            }}
            @title={{i18n "styleguide.sections.select.toggle_example"}}
            @tryThis={{i18n "styleguide.sections.select.toggle_try_this"}}
          >
            <:default>
              <div class="select-examples__control">
                <ToggleListSelectExample />
              </div>
            </:default>
            <:note>
              {{~i18n "styleguide.sections.select.toggle_note"~}}
            </:note>
          </StyleguideExample>
          <StyleguideExample
            @code={{staticToggleListSelectSource}}
            @description={{i18n
              "styleguide.sections.select.static_toggle_description"
            }}
            @title={{i18n "styleguide.sections.select.static_toggle_example"}}
            @tryThis={{i18n
              "styleguide.sections.select.static_toggle_try_this"
            }}
          >
            <div class="select-examples__control">
              <StaticToggleListSelectExample />
            </div>
          </StyleguideExample>
          <StyleguideExample
            @code={{panelChipsSelectSource}}
            @description={{i18n
              "styleguide.sections.select.panel_chips_description"
            }}
            @title={{i18n "styleguide.sections.select.panel_chips_example"}}
            @tryThis={{i18n "styleguide.sections.select.panel_chips_try_this"}}
          >
            <div class="select-examples__control"><PanelChipsSelectExample
              /></div>
          </StyleguideExample>
          <StyleguideExample
            @code={{noneSelectSource}}
            @description={{i18n "styleguide.sections.select.none_description"}}
            @title={{i18n "styleguide.sections.select.none_example"}}
            @tryThis={{i18n "styleguide.sections.select.none_try_this"}}
          >
            <div class="select-examples__control"><NoneSelectExample /></div>
          </StyleguideExample>
          <StyleguideExample
            @code={{clearableSelectSource}}
            @description={{i18n
              "styleguide.sections.select.clearable_description"
            }}
            @title={{i18n "styleguide.sections.select.clearable_example"}}
            @tryThis={{i18n "styleguide.sections.select.clearable_try_this"}}
          >
            <div class="select-examples__control"><ClearableSelectExample
              /></div>
          </StyleguideExample>
          <StyleguideExample
            @code={{clearableMultipleSelectSource}}
            @description={{i18n
              "styleguide.sections.select.clearable_multi_description"
            }}
            @title={{i18n "styleguide.sections.select.clearable_multi_example"}}
            @tryThis={{i18n
              "styleguide.sections.select.clearable_multi_try_this"
            }}
          >
            <div class="select-examples__control">
              <ClearableMultipleSelectExample />
            </div>
          </StyleguideExample>
          <StyleguideExample
            @code={{lockedValuesSelectSource}}
            @description={{i18n
              "styleguide.sections.select.locked_description"
            }}
            @title={{i18n "styleguide.sections.select.locked_example"}}
            @tryThis={{i18n "styleguide.sections.select.locked_try_this"}}
          >
            <div class="select-examples__control">
              <LockedValuesSelectExample />
            </div>
          </StyleguideExample>
          <StyleguideExample
            @code={{lockedValuesStripSelectSource}}
            @description={{i18n
              "styleguide.sections.select.locked_strip_description"
            }}
            @title={{i18n "styleguide.sections.select.locked_strip_example"}}
            @tryThis={{i18n "styleguide.sections.select.locked_strip_try_this"}}
          >
            <div class="select-examples__control">
              <LockedValuesStripSelectExample />
            </div>
          </StyleguideExample>
          <StyleguideExample
            @code={{lockedGroupsSelectSource}}
            @description={{i18n
              "styleguide.sections.select.locked_groups_description"
            }}
            @title={{i18n "styleguide.sections.select.locked_groups_example"}}
            @tryThis={{i18n
              "styleguide.sections.select.locked_groups_try_this"
            }}
          >
            <div class="select-examples__control">
              <LockedGroupsSelectExample />
            </div>
          </StyleguideExample>
          <StyleguideExample
            @code={{disabledSelectSource}}
            @description={{i18n
              "styleguide.sections.select.disabled_description"
            }}
            @title={{i18n "styleguide.sections.select.disabled_example"}}
          >
            <div class="select-examples__control"><DisabledSelectExample
              /></div>
          </StyleguideExample>
          <StyleguideExample
            @code={{minimumSelectSource}}
            @description={{i18n
              "styleguide.sections.select.minimum_description"
            }}
            @title={{i18n "styleguide.sections.select.minimum_example"}}
            @tryThis={{i18n "styleguide.sections.select.minimum_try_this"}}
          >
            <div class="select-examples__control"><MinimumSelectExample /></div>
          </StyleguideExample>
          <StyleguideExample
            @code={{pickEventsSelectSource}}
            @description={{i18n
              "styleguide.sections.select.pick_events_description"
            }}
            @title={{i18n "styleguide.sections.select.pick_events_example"}}
            @tryThis={{i18n "styleguide.sections.select.pick_events_try_this"}}
          >
            <div class="select-examples__control"><PickEventsSelectExample
              /></div>
          </StyleguideExample>
        </Group>

        <Group @id="keyboard"><SelectKeyboard /></Group>

        <Group @id="list">
          <StyleguideExample
            @code={{listHideSelectedSource}}
            @description={{i18n
              "styleguide.sections.select.list_hide_selected_description"
            }}
            @title={{i18n
              "styleguide.sections.select.list_hide_selected_example"
            }}
            @tryThis={{i18n
              "styleguide.sections.select.list_hide_selected_try_this"
            }}
          >
            <div class="select-examples__control"><ListHideSelectedExample
              /></div>
          </StyleguideExample>
          <StyleguideExample
            @code={{listHeaderFooterSource}}
            @description={{i18n
              "styleguide.sections.select.list_header_footer_description"
            }}
            @title={{i18n
              "styleguide.sections.select.list_header_footer_example"
            }}
            @tryThis={{i18n
              "styleguide.sections.select.list_header_footer_try_this"
            }}
          >
            <div class="select-examples__control"><ListHeaderFooterExample
              /></div>
          </StyleguideExample>
          <StyleguideExample
            @code={{listPaginatedSource}}
            @description={{i18n
              "styleguide.sections.select.list_paginated_description"
            }}
            @title={{i18n "styleguide.sections.select.list_paginated_example"}}
            @tryThis={{i18n
              "styleguide.sections.select.list_paginated_try_this"
            }}
          >
            <div class="select-examples__control"><ListPaginatedExample /></div>
          </StyleguideExample>
          <StyleguideExample
            @code={{listLoadingSource}}
            @description={{i18n
              "styleguide.sections.select.list_loading_description"
            }}
            @title={{i18n "styleguide.sections.select.list_loading_example"}}
            @tryThis={{i18n "styleguide.sections.select.list_loading_try_this"}}
          >
            <div class="select-examples__control"><ListLoadingExample /></div>
          </StyleguideExample>
          <StyleguideExample
            @code={{listLockedSource}}
            @description={{i18n
              "styleguide.sections.select.list_locked_description"
            }}
            @title={{i18n "styleguide.sections.select.list_locked_example"}}
            @tryThis={{i18n "styleguide.sections.select.list_locked_try_this"}}
          >
            <ListLockedExample />
          </StyleguideExample>
          <StyleguideExample
            @code={{listPanelSource}}
            @description={{i18n
              "styleguide.sections.select.list_panel_description"
            }}
            @title={{i18n "styleguide.sections.select.list_panel_example"}}
            @tryThis={{i18n "styleguide.sections.select.list_panel_try_this"}}
          >
            <ListPanelExample />
          </StyleguideExample>
          <StyleguideExample
            @code={{singleListSelectSource}}
            @description={{i18n
              "styleguide.sections.select.list_single_description"
            }}
            @title={{i18n "styleguide.sections.select.list_single_example"}}
            @tryThis={{i18n "styleguide.sections.select.list_single_try_this"}}
          >
            <div class="select-examples__control"><SingleListSelectExample
              /></div>
          </StyleguideExample>
        </Group>

        <Group @id="extensions"><SelectExtensions /></Group>

        <Group @id="showcases"><SelectShowcases /></Group>
      </StyleguideGroups>
    {{/if}}
  </template>
}
