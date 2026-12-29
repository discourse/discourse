import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import DSelect from "discourse/ui-kit/select/d-select";
import { i18n } from "discourse-i18n";
import {
  BIRDS,
  SPACECRAFT,
  trackingModes,
} from "../../../lib/select-fixtures.js";

/**
 * The page's opening statement: three selects side by side at real composer density.
 *
 * Every other example on this page shows one control alone in a box, which is the arrangement
 * least able to reveal whether the component is a coherent system. Sitting three instances on
 * one row is where trigger height, baseline alignment, icon optical size and chip wrapping are
 * actually judged — and it is the only place a reader sees the component doing a whole job
 * rather than demonstrating an argument.
 *
 * All three rest filled, because a filled trigger is what a user sees almost all of the time.
 */
export default class SelectHero extends Component {
  @tracked birdValue = ["swift", "barn-owl"];
  @tracked spacecraftValue = 305;
  @tracked trackingValue = "sidereal";

  spacecraft = SPACECRAFT;

  get birdItems() {
    return BIRDS.map((bird) => ({
      ...bird,
      // Never the bare number: a trailing "12483" would be announced as part of the option's
      // name, so the row would read "Robin 12483".
      countLabel: i18n("styleguide.sections.select.hero.bird_sightings", {
        count: bird.count,
      }),
    }));
  }

  get trackingModes() {
    return trackingModes();
  }

  @action
  updateBirds(value) {
    this.birdValue = value;
  }

  @action
  updateSpacecraft(value) {
    this.spacecraftValue = value;
  }

  @action
  updateTracking(value) {
    this.trackingValue = value;
  }

  <template>
    <section class="select-hero" data-test-select-hero>
      <p class="select-hero__caption">
        {{i18n "styleguide.sections.select.hero.caption"}}
      </p>

      {{! Plain divs, never labels. A label element forwards every click inside it to its first
      labelable descendant — and a chip's remove button is labelable, so wrapping a multi-select
      in one made clicking anywhere in the field (the caret included) delete the first chip. The
      accessible name comes from the label argument instead, matching the visible text. }}
      <div class="select-hero__row">
        <div class="select-hero__field">
          <span aria-hidden="true" class="select-hero__label">
            {{i18n "styleguide.sections.select.hero.spacecraft"}}
          </span>
          <DSelect
            @identifier="sg-hero-spacecraft"
            @labelField="name"
            @onChange={{this.updateSpacecraft}}
            @options={{this.spacecraft}}
            @texts={{hash
              ariaLabel=(i18n "styleguide.sections.select.hero.spacecraft")
              placeholder=(i18n "styleguide.sections.select.hero.spacecraft")
            }}
            @value={{this.spacecraftValue}}
          >
            {{! A craft is a glyph and a name, which no argument can draw. }}
            <:selection as |option|>
              <span class="select-examples__row --glyph">
                <svg
                  aria-hidden="true"
                  class="select-examples__craft --small"
                  style={{option.record.glyphStyle}}
                  viewBox="0 0 48 48"
                >
                  <use
                    href="/plugins/styleguide/images/glyph.svg#select-craft"
                  ></use>
                </svg>
                {{option.label}}
              </span>
            </:selection>
            <:option as |option|>
              <span class="select-examples__row --glyph">
                <svg
                  aria-hidden="true"
                  class="select-examples__craft --small"
                  style={{option.record.glyphStyle}}
                  viewBox="0 0 48 48"
                >
                  <use
                    href="/plugins/styleguide/images/glyph.svg#select-craft"
                  ></use>
                </svg>
                <span class="select-examples__primary">{{option.label}}</span>
              </span>
            </:option>
          </DSelect>
        </div>

        <div class="select-hero__field select-hero__field--wide">
          <span aria-hidden="true" class="select-hero__label">
            {{i18n "styleguide.sections.select.hero.birds"}}
          </span>
          <DSelect
            @identifier="sg-hero-birds"
            @labelField="label"
            @multiple={{true}}
            @onChange={{this.updateBirds}}
            @options={{this.birdItems}}
            @texts={{hash
              ariaLabel=(i18n "styleguide.sections.select.hero.birds")
              placeholder=(i18n "styleguide.sections.select.hero.birds")
            }}
            @value={{this.birdValue}}
            @valueField="slug"
          >
            {{! No selection block: the chip is the bird's name, which is exactly the default. }}
            <:option as |option|>
              <span class="select-examples__row --glyph">
                {{dIcon option.record.icon}}
                <span class="select-examples__primary">{{option.label}}</span>
                <span
                  class="select-examples__meta"
                >{{option.record.countLabel}}</span>
              </span>
            </:option>
          </DSelect>
        </div>

        <div class="select-hero__field">
          <span aria-hidden="true" class="select-hero__label">
            {{i18n "styleguide.sections.select.hero.tracking"}}
          </span>
          <DSelect
            @iconField="icon"
            @identifier="sg-hero-tracking"
            @labelField="title"
            @onChange={{this.updateTracking}}
            @options={{this.trackingModes}}
            @texts={{hash
              ariaLabel=(i18n "styleguide.sections.select.hero.tracking")
            }}
            @value={{this.trackingValue}}
            @valueField="mode"
            @variant="static"
          />
        </div>
      </div>
    </section>
  </template>
}
