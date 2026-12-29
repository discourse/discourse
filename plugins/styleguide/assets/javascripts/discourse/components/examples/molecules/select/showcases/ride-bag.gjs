import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import DSelect from "discourse/ui-kit/select/d-select";
import { i18n } from "discourse-i18n";

export default class RideBagSelectExample extends Component {
  @tracked
  items = [
    ["spare-tube", "Spare tube", 412, "life-ring"],
    ["mini-pump", "Mini pump", 388, "wind"],
    ["multi-tool", "Multi-tool", 351, "screwdriver-wrench"],
    ["rain-jacket", "Rain jacket", 207, "cloud-rain"],
    ["front-light", "Front light", 199, "lightbulb"],
    ["energy-bars", "Energy bars", 143, "cookie-bite"],
    ["tyre-levers", "Tyre levers", 96, "wrench"],
    ["chain-lube", "Chain lube", 41, "droplet"],
  ].map(([slug, label, count, icon]) => ({ slug, label, count, icon }));
  @tracked value = ["spare-tube", "mini-pump", "multi-tool", "front-light"];

  @action
  allowCreate(filter, items) {
    const slug = this.#slug(filter);
    return slug.length > 0 && !items.some((item) => item.slug === slug);
  }

  @action
  createOption(filter) {
    const label = filter.trim();
    return { isNew: true, label, slug: this.#slug(label) };
  }

  @action
  source() {
    return this.items;
  }

  @action
  update(value, records) {
    this.value = value;
    const created = records.filter(
      (record) => record.isNew && !this.items.includes(record)
    );
    if (created.length > 0) {
      this.items = [...this.items, ...created];
    }
  }

  #slug(label) {
    return label
      .trim()
      .toLowerCase()
      .replaceAll(/[^a-z0-9]+/g, "-")
      .replaceAll(/(^-|-$)/g, "");
  }

  <template>
    <DSelect
      @allowCreate={{this.allowCreate}}
      @clearMode="button"
      @createOption={{this.createOption}}
      @identifier="sg-ride-bag"
      @labelField="label"
      @multiple={{true}}
      @onChange={{this.update}}
      @options={{this.source}}
      @texts={{hash
        placeholder=(i18n
          "styleguide.sections.select.showcases.ride_bag.placeholder"
        )
        searchPlaceholder=(i18n
          "styleguide.sections.select.showcases.ride_bag.search_placeholder"
        )
      }}
      @value={{this.value}}
      @valueField="slug"
      @variant="button"
    >
      <:option as |option|>
        <span class="select-examples__row --glyph">
          {{#if option.create}}
            {{dIcon "plus"}}
            <span class="select-examples__primary">
              {{i18n
                "styleguide.sections.select.showcases.ride_bag.create"
                item=option.label
              }}
            </span>
          {{else}}
            {{dIcon (if option.record.icon option.record.icon "box-archive")}}
            <span class="select-examples__primary">{{option.label}}</span>
            <span class="select-examples__meta">{{option.record.count}}</span>
          {{/if}}
        </span>
      </:option>
    </DSelect>
  </template>
}
