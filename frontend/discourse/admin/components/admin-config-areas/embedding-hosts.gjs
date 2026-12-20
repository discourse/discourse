import Component from "@glimmer/component";
import { action } from "@ember/object";
import { service } from "@ember/service";
import { trustHTML } from "@ember/template";
import AdminConfigAreaCard from "discourse/admin/components/admin-config-area-card";
import AdminConfigAreaEmptyList from "discourse/admin/components/admin-config-area-empty-list";
import EmbeddableHost from "discourse/admin/components/embeddable-host";
import { adminPageRoute } from "discourse/admin/lib/admin-detail-routes";
import SiteSetting from "discourse/admin/models/site-setting";
import PluginOutlet from "discourse/components/plugin-outlet";
import lazyHash from "discourse/helpers/lazy-hash";
import { popupAjaxError } from "discourse/lib/ajax-error";
import { removeValueFromArray } from "discourse/lib/array-tools";
import DHighlightedCode from "discourse/ui-kit/d-highlighted-code";
import DToggleSwitch from "discourse/ui-kit/d-toggle-switch";
import { i18n } from "discourse-i18n";

// The embeddable hosts of `@embedding`, with the embed code snippet.
export default class EmbeddingHosts extends Component {
  @service site;
  @service siteSettings;

  get newRoute() {
    return adminPageRoute("adminEmbedding.new", [], this.siteSettings).route;
  }

  get fullAppMode() {
    return this.siteSettings.embed_full_app;
  }

  get showEmbeddingCode() {
    return this.site.desktopView;
  }

  get embeddingCode() {
    const fullAppLines = this.fullAppMode
      ? `
      fullApp: true,
      embedHeight: '800px',
      // lazyLoad: false, // disable native lazy loading of the iframe
      // dynamicHeight: true,
      // embedMinHeight: '400',
      // embedMaxHeight: '900',`
      : "";

    return `<div id='discourse-comments'></div>
  <meta name='discourse-username' content='DISCOURSE_USERNAME'>

  <script type="text/javascript">
    DiscourseEmbed = {
      discourseUrl: '${this.args.embedding.base_url}/',
      discourseEmbedUrl: 'EMBED_URL',${fullAppLines}
      // className: 'CLASS_NAME',
    };

    (function() {
      var d = document.createElement('script'); d.type = 'text/javascript'; d.async = true;
      d.src = DiscourseEmbed.discourseUrl + 'javascripts/embed.js';
      (document.getElementsByTagName('head')[0] || document.getElementsByTagName('body')[0]).appendChild(d);
    })();
  </script>`;
  }

  @action
  async toggleFullAppMode() {
    const previousValue = this.siteSettings.embed_full_app;
    this.siteSettings.embed_full_app = !previousValue;

    try {
      await SiteSetting.update("embed_full_app", !previousValue);
    } catch (err) {
      this.siteSettings.embed_full_app = previousValue;
      popupAjaxError(err);
    }
  }

  @action
  deleteHost(host) {
    removeValueFromArray(this.args.embedding.embeddable_hosts, host);
  }

  <template>
    {{#if @embedding.embeddable_hosts}}
      <div class="admin-embedding-index__full-app-toggle">
        <DToggleSwitch
          aria-label={{i18n "admin.embedding.full_app_mode"}}
          @state={{this.fullAppMode}}
          {{on "click" this.toggleFullAppMode}}
        />
        <div class="admin-embedding-index__full-app-toggle-text">
          <span class="admin-embedding-index__full-app-toggle-label">
            {{i18n "admin.embedding.full_app_mode"}}
          </span>
          <span class="admin-embedding-index__full-app-toggle-description">
            {{i18n "admin.embedding.full_app_mode_description"}}
          </span>
        </div>
      </div>

      {{#if this.showEmbeddingCode}}
        <AdminConfigAreaCard
          class="admin-embedding-index__code"
          @collapsable={{true}}
          @collapsed={{true}}
          @heading="admin.embedding.configuration_snippet"
        >
          <:content>
            {{trustHTML (i18n "admin.embedding.sample")}}
            <DHighlightedCode @code={{this.embeddingCode}} @lang="html" />
          </:content>
        </AdminConfigAreaCard>
      {{/if}}

      <table class="d-table">
        <thead class="d-table__header">
          <th class="d-table__header-cell">{{i18n "admin.embedding.host"}}</th>
          <th class="d-table__header-cell">{{i18n
              "admin.embedding.allowed_paths"
            }}</th>
          <th class="d-table__header-cell">{{i18n
              "admin.embedding.category"
            }}</th>
          <th class="d-table__header-cell">{{i18n "admin.embedding.tags"}}</th>
          {{#if @embedding.embed_by_username}}
            <th class="d-table__header-cell">{{i18n
                "admin.embedding.post_author_with_default"
                author=@embedding.embed_by_username
              }}</th>
          {{else}}
            <th class="d-table__header-cell">{{i18n
                "admin.embedding.post_author"
              }}</th>
          {{/if}}
        </thead>
        <tbody class="d-table__body">
          {{#each @embedding.embeddable_hosts as |host|}}
            <EmbeddableHost @deleteHost={{this.deleteHost}} @host={{host}} />
          {{/each}}
        </tbody>
      </table>
    {{else}}
      <AdminConfigAreaEmptyList
        @ctaClass="admin-embedding__add-host"
        @ctaLabel="admin.embedding.add_host"
        @ctaRoute={{this.newRoute}}
        @emptyLabel="admin.embedding.get_started"
      />
    {{/if}}

    <PluginOutlet
      @name="after-embeddable-hosts-table"
      @outletArgs={{lazyHash embedding=@embedding}}
    />
  </template>
}
