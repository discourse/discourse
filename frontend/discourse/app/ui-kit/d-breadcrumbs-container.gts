import Component from "@glimmer/component";
import { service } from "@ember/service";
import { modifier } from "ember-modifier";
import type { BreadcrumbsService } from "discourse/ui-kit/d-breadcrumbs-item";
import dConcatClass from "discourse/ui-kit/helpers/d-concat-class";

interface DBreadcrumbsContainerSignature {
  Args: {
    /** Classes added to each item. */
    additionalItemClasses?: string;

    /** Classes added to each item's link. */
    additionalLinkClasses?: string;
  };

  Element: HTMLUListElement;
}

export default class DBreadcrumbsContainer extends Component<DBreadcrumbsContainerSignature> {
  @service declare breadcrumbs: BreadcrumbsService;

  registerContainer = modifier((element: HTMLElement) => {
    const container = { element };

    this.breadcrumbs.containers.add(container);
    return () => this.breadcrumbs.containers.delete(container);
  });

  /**
   * The registered items, skipping any whose label repeats an earlier one, so
   * a trail added ahead of a page's own items doesn't show a crumb twice, and
   * any after the last item that ends the trail.
   */
  get items() {
    const labels = new Set<string>();
    const items = [...this.breadcrumbs.items].filter((item) => {
      if (labels.has(item.args.label)) {
        return false;
      }
      labels.add(item.args.label);
      return true;
    });
    const end = items.map((item) => !!item.args.endsTrail).lastIndexOf(true);
    return end === -1 ? items : items.slice(0, end + 1);
  }

  get lastItemIndex() {
    return this.items.length - 1;
  }

  <template>
    <ul class="d-breadcrumbs" ...attributes {{this.registerContainer}}>
      {{#each this.items as |item index|}}
        {{#let item.templateForContainer as |Template|}}
          <Template
            aria-current={{if (eq index this.lastItemIndex) "page"}}
            class={{dConcatClass "d-breadcrumbs__item" @additionalItemClasses}}
            @isLast={{eq index this.lastItemIndex}}
            @linkClass={{dConcatClass
              "d-breadcrumbs__link"
              @additionalLinkClasses
            }}
          />
        {{/let}}
      {{/each}}
    </ul>
  </template>
}
