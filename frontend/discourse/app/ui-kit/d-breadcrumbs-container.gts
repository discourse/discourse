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
   * The registered items, those leading the trail first (one can register
   * after the page's own when the trail changes), skipping any other that
   * repeats the label of one leading it (the same place, named by the page's
   * own items too), and any after the last item that ends the trail.
   */
  get items() {
    const all = [...this.breadcrumbs.items];
    const leading = all.filter((item) => item.args.leadsTrail);
    const labels = new Set(leading.map((item) => item.args.label));
    const items = [
      ...leading,
      ...all.filter(
        (item) => !item.args.leadsTrail && !labels.has(item.args.label)
      ),
    ];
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
