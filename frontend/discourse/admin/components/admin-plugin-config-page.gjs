import Component from "@glimmer/component";
import { service } from "@ember/service";
import AdminFeatureShell from "discourse/admin/components/admin-feature-shell";
import { headerActionComponentForPlugin } from "discourse/lib/admin-plugin-header-actions";
import DBreadcrumbsItem from "discourse/ui-kit/d-breadcrumbs-item";
import DNavItem from "discourse/ui-kit/d-nav-item";
import DPageHeader from "discourse/ui-kit/d-page-header";
import { i18n } from "discourse-i18n";
import AdminPluginConfigArea from "./admin-plugin-config-area.gjs";

export default class AdminPluginConfigPage extends Component {
  @service adminPluginNavManager;

  get actionsOutletName() {
    return `admin-plugin-config-page-actions-${this.args.plugin.dasherizedName}`;
  }

  get headerActionComponent() {
    return headerActionComponentForPlugin(this.args.plugin.dasherizedName);
  }

  // Derived from @plugin rather than the service's currentPlugin, which
  // switches mid-transition while this page still renders the previous plugin.
  get configNavLinks() {
    return this.adminPluginNavManager.configNavFor(this.args.plugin).links;
  }

  get hideTabs() {
    return this.configNavLinks.length <= 1;
  }

  linkText(navLink) {
    if (navLink.label) {
      return i18n(navLink.label);
    } else {
      return navLink.text;
    }
  }

  <template>
    {{! Spike: with admin_new_navigation, a plugin page a feature tab opens
        renders in that feature's header and tabs instead of its own. }}
    <AdminFeatureShell
      @headerActionComponent={{this.headerActionComponent}}
      as |inFeature|
    >
      <div class="admin-plugin-config-page">
        {{#unless inFeature}}
          <DPageHeader
            @descriptionLabel={{@plugin.about}}
            @headerActionComponent={{this.headerActionComponent}}
            @hideTabs={{this.hideTabs}}
            @learnMoreUrl={{@plugin.linkUrl}}
            @titleLabel={{@plugin.nameTitleized}}
          >
            <:breadcrumbs>
              <DBreadcrumbsItem @label={{i18n "admin_title"}} @path="/admin" />
              <DBreadcrumbsItem
                @label={{i18n "admin.plugins.title"}}
                @path="/admin/plugins"
              />
              <DBreadcrumbsItem
                @label={{@plugin.nameTitleized}}
                @path="/admin/plugins/{{@plugin.name}}"
              />
            </:breadcrumbs>
            <:tabs>
              {{#each this.configNavLinks as |navLink|}}
                <DNavItem
                  class="admin-plugin-config-page__top-nav-item"
                  title={{this.linkText navLink}}
                  @currentWhen={{navLink.currentWhen}}
                  @i18nLabel={{this.linkText navLink}}
                  @route={{navLink.route}}
                  @routeParam={{@plugin.id}}
                >
                  {{this.linkText navLink}}
                </DNavItem>
              {{/each}}
            </:tabs>
          </DPageHeader>
        {{/unless}}

        <div class="admin-plugin-config-page__content">
          <div
            class="admin-plugin-config-page__main-area -without-inner-sidebar"
          >
            <AdminPluginConfigArea>
              {{yield}}
            </AdminPluginConfigArea>
          </div>
        </div>
      </div>
    </AdminFeatureShell>
  </template>
}
