import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { schedule } from "@ember/runloop";
import { service } from "@ember/service";
import Form from "discourse/components/form";
import EmailGroupUserChooser from "discourse/select-kit/components/email-group-user-chooser";
import UserChooser from "discourse/select-kit/components/user-chooser";
import DButton from "discourse/ui-kit/d-button";
import DModal from "discourse/ui-kit/d-modal";
import DModalCancel from "discourse/ui-kit/d-modal-cancel";
import DTabs from "discourse/ui-kit/d-tabs";
import DSelectUser from "discourse/ui-kit/select/recipes/users/d-select-user";
import { i18n } from "discourse-i18n";
import {
  defaultBlog,
  findBlog,
} from "discourse/plugins/blog/discourse/lib/site-blogs";

const KINDS = ["article", "page"];

function withoutSlash(path) {
  return path.replace(/^\/+/, "");
}

export default class BlogArticleSettings extends Component {
  @service dialog;
  @service site;
  @service siteSettings;

  @tracked kind = this.#savedKind;
  @tracked saving = false;
  @tracked tab = "general";
  data = this.#snapshot();
  #form;
  #suggestedPath = this.data.path;

  get publication() {
    return this.args.model.publication;
  }

  get isArticle() {
    return this.kind === "article";
  }

  get canPickBlog() {
    return this.site.blogs?.length > 1 && this.publication.can_change_blog;
  }

  get kindOptions() {
    return KINDS.map((id) => ({
      id,
      name: i18n(`blog.article_settings.kind_${id}`),
    }));
  }

  get #savedKind() {
    return this.publication.page ? "page" : "article";
  }

  @action
  pathPrefix(blogId) {
    const blog = findBlog(this.site, blogId) || defaultBlog(this.site);
    if (!blog) {
      return "/";
    }
    const { pathname } = new URL(blog.base_url, window.location.origin);
    return `${pathname.replace(/\/$/, "")}/`;
  }

  // Nobody is credited twice: not the topic's owner, nor the chosen author.
  @action
  coAuthorExclusions(author) {
    return [...this.args.model.coAuthorExclusions, ...author];
  }

  @action
  registerForm(api) {
    this.#form = api;
  }

  @action
  setKind(kind, { set }) {
    set("kind", kind);
    this.kind = kind;
    const suggestion = this.publication.generated_paths?.[kind];
    if (!suggestion || this.#form.get("path") !== this.#suggestedPath) {
      return;
    }
    this.#suggestedPath = withoutSlash(suggestion);
    set("path", this.#suggestedPath);
  }

  @action
  setTab(tab) {
    this.tab = tab;
  }

  // Only the open tab's fields are rendered, so the one required field is
  // brought back before the form checks itself.
  @action
  async submitForm() {
    if (!this.#form.get("path") && this.tab !== "general") {
      this.tab = "general";
      await new Promise((resolve) => schedule("afterRender", resolve));
    }
    return this.#form.submit();
  }

  @action
  confirmClose() {
    if (!this.#form?.isDirty) {
      return true;
    }
    return this.dialog.confirm({
      message: i18n("blog.article_settings.discard_confirm"),
    });
  }

  @action
  async cancel() {
    if (await this.confirmClose()) {
      this.args.closeModal();
    }
  }

  @action
  setCover(upload, { set }) {
    set("cover_upload_id", upload?.id ?? "");
    set("cover_url", upload?.url ?? "");
  }

  @action
  async save({ kind, ...settings }) {
    this.saving = true;
    try {
      const typed = withoutSlash(settings.path);
      // An untouched suggestion is sent as the saved path, so it keeps following the title.
      const path =
        typed === this.#suggestedPath ? this.publication.path : `/${typed}`;
      if (
        await this.args.model.onSave({
          ...settings,
          path,
          page: kind === "page",
        })
      ) {
        this.args.closeModal();
      }
    } finally {
      this.saving = false;
    }
  }

  #snapshot() {
    const publication = this.publication;
    return {
      kind: this.#savedKind,
      blog_id: publication.blog_id,
      path: withoutSlash(publication.path),
      excerpt: publication.excerpt || "",
      meta_description: publication.meta_description || "",
      canonical_url: publication.canonical_url || "",
      cover_upload_id: publication.cover_upload_id || "",
      cover_url: publication.cover_url || "",
      cover_alt: publication.cover_alt || "",
      co_authors: publication.co_authors || [],
      author: publication.author ? [publication.author] : [],
      featured: publication.featured,
    };
  }

  <template>
    <DModal
      class="blog-article-settings"
      @beforeClose={{this.confirmClose}}
      @closeModal={{@closeModal}}
      @title={{i18n "blog.panel.settings"}}
    >
      <:body>
        <Form
          class="blog-article-settings__form"
          @commitOnSubmit={{false}}
          @data={{this.data}}
          @onRegisterApi={{this.registerForm}}
          @onSubmit={{this.save}}
          as |form draft|
        >
          <DTabs
            class="blog-article-settings__tabs"
            @active={{this.tab}}
            @label={{i18n "blog.panel.settings"}}
            @onActivate={{this.setTab}}
            as |tabs|
          >
            <tabs.Tab
              @key="general"
              @label={{i18n "blog.article_settings.tab_general"}}
            >
              <form.Section>
                <form.Field
                  @format="full"
                  @name="kind"
                  @onSet={{this.setKind}}
                  @showOptional={{false}}
                  @title={{i18n "blog.article_settings.kind"}}
                  @type="select"
                  as |field|
                >
                  <field.Control
                    @includeNone={{false}}
                    @options={{this.kindOptions}}
                    @variant="static"
                  />
                </form.Field>
                {{#if this.canPickBlog}}
                  <form.Field
                    @description={{i18n "blog.blog_field_hint"}}
                    @format="full"
                    @name="blog_id"
                    @showOptional={{false}}
                    @title={{i18n "blog.blog_field"}}
                    @type="select"
                    as |field|
                  >
                    <field.Control
                      @includeNone={{false}}
                      @options={{this.site.blogs}}
                    />
                  </form.Field>
                {{/if}}
                <form.Field
                  @format="full"
                  @name="path"
                  @title={{i18n "blog.path"}}
                  @type="input"
                  @validation="required"
                  as |field|
                ><field.Control
                    maxlength="240"
                    @before={{this.pathPrefix draft.blog_id}}
                  /></form.Field>
                <form.Field
                  @description={{i18n "blog.excerpt_hint"}}
                  @format="full"
                  @name="excerpt"
                  @showOptional={{false}}
                  @title={{i18n "blog.excerpt"}}
                  @type="input"
                  as |field|
                ><field.Control maxlength="1000" /></form.Field>
                <form.Field
                  @description={{i18n "blog.cover_hint"}}
                  @format="full"
                  @name="cover_url"
                  @onSet={{this.setCover}}
                  @showOptional={{false}}
                  @title={{i18n "blog.cover"}}
                  @type="image"
                  as |field|
                ><field.Control @type="blog_cover" /></form.Field>
                <form.Field
                  @description={{i18n "blog.cover_alt_hint"}}
                  @format="full"
                  @name="cover_alt"
                  @showOptional={{false}}
                  @title={{i18n "blog.cover_alt"}}
                  @type="input"
                  as |field|
                ><field.Control maxlength="500" /></form.Field>
                {{#if this.isArticle}}
                  <form.Field
                    @format="full"
                    @name="featured"
                    @showOptional={{false}}
                    @title={{i18n "blog.featured"}}
                    @type="toggle"
                    as |field|
                  ><field.Control /></form.Field>
                {{/if}}
              </form.Section>
            </tabs.Tab>
            <tabs.Tab
              @key="seo"
              @label={{i18n "blog.article_settings.tab_seo"}}
            >
              <form.Section>
                <form.Field
                  @description={{i18n "blog.meta_description_hint"}}
                  @format="full"
                  @name="meta_description"
                  @showOptional={{false}}
                  @title={{i18n "blog.meta_description"}}
                  @type="textarea"
                  as |field|
                ><field.Control maxlength="500" @rows={{2}} /></form.Field>
                <form.Field
                  @description={{i18n "blog.canonical_url_hint"}}
                  @format="full"
                  @name="canonical_url"
                  @showOptional={{false}}
                  @title={{i18n "blog.canonical_url"}}
                  @type="input"
                  as |field|
                ><field.Control
                    maxlength="1000"
                    placeholder={{this.publication.url}}
                    @type="url"
                  /></form.Field>
              </form.Section>
            </tabs.Tab>
            {{#if this.isArticle}}
              <tabs.Tab
                @key="authors"
                @label={{i18n "blog.article_settings.tab_authors"}}
              >
                <form.Section>
                  <form.Field
                    @description={{i18n "blog.author_hint"}}
                    @format="full"
                    @name="author"
                    @showOptional={{false}}
                    @title={{i18n "blog.author"}}
                    @type="custom"
                    as |field|
                  >
                    <field.Control>
                      {{! TODO (select-kit-replacement-cleanup) }}
                      {{#if this.siteSettings.enable_new_select_controls}}
                        <DSelectUser
                          @describedBy={{field.describedBy}}
                          @disabled={{field.disabled}}
                          @exclude={{draft.co_authors}}
                          @id={{field.id}}
                          @includeGroups="visible"
                          @invalid={{if field.error true false}}
                          @maximum={{1}}
                          @multiple={{true}}
                          @onChange={{field.set}}
                          @searchParams={{hash blogAuthorGroups=true}}
                          @texts={{hash ariaLabel=field.title}}
                          @value={{field.value}}
                        />
                      {{else}}
                        {{! TODO (select-kit-replacement-cleanup) }}
                        <EmailGroupUserChooser
                          @onChange={{field.set}}
                          @options={{hash
                            maximum=1
                            includeGroups=true
                            customSearchOptions=(hash blogAuthorGroups=true)
                            excludedUsernames=draft.co_authors
                          }}
                          @value={{field.value}}
                        />
                      {{/if}}
                    </field.Control>
                  </form.Field>
                  <form.Field
                    @description={{i18n "blog.co_authors_hint"}}
                    @format="full"
                    @name="co_authors"
                    @showOptional={{false}}
                    @title={{i18n "blog.co_authors"}}
                    @type="custom"
                    as |field|
                  >
                    <field.Control>
                      {{! TODO (select-kit-replacement-cleanup) }}
                      {{#if this.siteSettings.enable_new_select_controls}}
                        <DSelectUser
                          @describedBy={{field.describedBy}}
                          @disabled={{field.disabled}}
                          @exclude={{this.coAuthorExclusions draft.author}}
                          @id={{field.id}}
                          @invalid={{if field.error true false}}
                          @maximum={{10}}
                          @multiple={{true}}
                          @onChange={{field.set}}
                          @texts={{hash ariaLabel=field.title}}
                          @value={{field.value}}
                        />
                      {{else}}
                        {{! TODO (select-kit-replacement-cleanup) }}
                        <UserChooser
                          @onChange={{field.set}}
                          @options={{hash
                            maximum=10
                            excludedUsernames=(this.coAuthorExclusions
                              draft.author
                            )
                          }}
                          @value={{field.value}}
                        />
                      {{/if}}
                    </field.Control>
                  </form.Field>
                </form.Section>
              </tabs.Tab>
            {{/if}}
          </DTabs>
        </Form>
      </:body>
      <:footer>
        <DButton
          class="btn-primary blog-article-settings__save"
          @action={{this.submitForm}}
          @disabled={{this.saving}}
          @label="blog.save"
        />
        <DModalCancel @close={{this.cancel}} />
      </:footer>
    </DModal>
  </template>
}
