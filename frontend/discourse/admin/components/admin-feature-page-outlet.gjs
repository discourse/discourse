import PluginOutlet from "discourse/components/plugin-outlet";
import lazyHash from "discourse/helpers/lazy-hash";

/**
 * Lets a plugin replace what a feature's tab shows (an upsell for a page that
 * isn't in a site's plan), or add around it with `{{yield}}`. It's around the
 * page, not in it, so a replaced page doesn't load.
 *
 * `admin-feature-tab` is on every tab, given its `item` and `tab`. A tab or
 * feature can name one of its own too: `outlet` in admin_features.yml.
 */
const AdminFeaturePageOutlet = <template>
  <PluginOutlet
    @name="admin-feature-tab"
    @outletArgs={{lazyHash item=@item tab=@tab}}
  >
    {{#let (or @tab.outlet @item.outlet) as |outletName|}}
      {{#if outletName}}
        <PluginOutlet
          @name={{outletName}}
          @outletArgs={{lazyHash item=@item tab=@tab}}
        >
          {{yield}}
        </PluginOutlet>
      {{else}}
        {{yield}}
      {{/if}}
    {{/let}}
  </PluginOutlet>
</template>;

export default AdminFeaturePageOutlet;
