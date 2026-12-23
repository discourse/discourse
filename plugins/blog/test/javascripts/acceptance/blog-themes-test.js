import {
  click,
  currentURL,
  fillIn as fillControl,
  find,
  triggerEvent,
  triggerKeyEvent,
  visit,
  waitFor,
  waitUntil,
} from "@ember/test-helpers";
import { test } from "qunit";
import sinon from "sinon";
import interceptClick from "discourse/lib/intercept-click";
import { addAdminFeatureTab } from "discourse/tests/helpers/admin-ia-helpers";
import {
  codeEditorCompletions,
  codeEditorValue,
  codeEditorView,
  fillInCodeEditor,
} from "discourse/tests/helpers/code-editor-helper";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import formKit from "discourse/tests/helpers/form-kit-helper";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";
import dSelect from "discourse/tests/helpers/ui-kit/select/d-select-helper";

function completionLabels() {
  return [
    ...document.querySelectorAll(
      ".cm-tooltip-autocomplete .cm-completionLabel"
    ),
  ].map((label) => label.textContent.trim());
}

async function typeAndComplete(view, text, expected) {
  // An open list survives a whole-document replacement, so close it first.
  if (document.querySelector(".cm-tooltip-autocomplete")) {
    await triggerKeyEvent(view.contentDOM, "keydown", "Escape");
    await waitUntil(() => !document.querySelector(".cm-tooltip-autocomplete"));
  }
  view.dispatch({
    changes: { from: 0, to: view.state.doc.length, insert: text },
    selection: { anchor: text.length },
    userEvent: "input.type",
  });
  try {
    await waitUntil(() => completionLabels().includes(expected));
  } catch {
    throw new Error(
      `"${text}" offered [${completionLabels()}], not "${expected}"`
    );
  }
  return completionLabels();
}

acceptance("Blog themes", function (needs) {
  needs.user({ admin: true });
  needs.settings({ blog_enabled: true, blog_custom_themes_enabled: true });
  needs.site({
    blogs: [{ id: 1, is_default: true, base_url: "https://blog.example.com" }],
  });

  let active;
  let draft;
  needs.hooks.beforeEach(() => {
    pretender.get("/admin/plugins/blog.json", () =>
      response({
        id: "blog",
        name: "blog",
        humanized_name: "Blog",
        authors: "Discourse",
        enabled: true,
        enabled_setting: "blog_enabled",
        has_settings: true,
        admin_route: { use_new_show_route: true, location: "blog" },
      })
    );
    pretender.get("/admin/plugins/blog/theme-authoring.json", () =>
      response({
        templates: Object.fromEntries(
          ["layout", "index", "article", "page", "about", "not_found"].map(
            (name) => [`template_${name}`, "<h1>{{ site.title }}</h1>"]
          )
        ),
        articles: [{ id: 1, title: "Published sample" }],
        has_page: false,
        variables: {
          site: { title: "Example blog" },
          article: {
            title: "Published sample",
            body_html: "<p>Sample body</p>",
          },
        },
      })
    );
    active = {
      id: "live",
      name: "Current appearance",
      revision: 2,
      preview_url: "https://blog.example.com/?blog_theme_preview=live",
      accent_color: "d64b2a",
      paper_color: "f5f0e6",
      ink_color: "19382d",
      css: "",
      javascript: "",
    };
    draft = {
      ...active,
      id: "candidate",
      name: "Candidate",
      revision: 1,
      preview_url: "https://blog.example.com/?blog_theme_preview=signed",
    };
    pretender.get("/admin/plugins/blog/themes.json", () =>
      response({ themes: [draft], active })
    );
    pretender.get("/admin/plugins/blog/themes/candidate.json", () =>
      response({ theme: draft, active })
    );
  });

  test("separates the themes list from focused theme editing and the blogs", async function (assert) {
    await visit("/admin/plugins/blog/themes");
    assert
      .dom(".admin-plugin-config-page__top-nav-item")
      .exists(
        { count: 3 },
        "Settings, Themes, and Blogs are distinct sections"
      );
    assert
      .dom(".blog-theme-editor__form")
      .doesNotExist("the list does not contain code editors");
    assert
      .dom(".blog-about__form")
      .doesNotExist("the About form is not mixed into the themes list");
    await click('[data-theme-id="candidate"] a');
    assert.strictEqual(
      currentURL(),
      "/admin/plugins/blog/themes/candidate/edit",
      "a theme opens its own URL"
    );
    assert
      .dom(".blog-themes")
      .doesNotExist("the list is absent from the focused editor");
    assert
      .dom(".blog-theme-editor__form")
      .exists("only the selected theme form is shown");
    assert
      .dom(".blog-theme-editor__javascript")
      .doesNotHaveAttribute("open", "JavaScript starts collapsed");
    for (const name of ["accent_color", "paper_color", "ink_color"]) {
      assert.true(
        Boolean(find(`[data-name="${name}"]`).closest(".form-kit__col")),
        `${name} retains its label containment`
      );
    }
  });

  test("lists blog themes in a tab of Themes, and reloads them there", async function (assert) {
    addAdminFeatureTab({
      item: "themes",
      after: "themes",
      tab: { id: "blog-themes", plugin: "blog" },
    });
    pretender.post("/admin/plugins/blog/themes/candidate/activate.json", () => {
      assert.step("activate");
      active = draft;
      return response(draft);
    });
    pretender.get("/admin/plugins/blog/themes.json", () => {
      assert.step("list");
      return response({ themes: [draft], active });
    });

    await visit("/admin/features/themes/blog-themes");
    assert
      .dom(".admin-feature-tab__page-embed .blog-theme-card")
      .exists({ count: 1 });

    await click(".blog-theme-card .theme-card__footer-menu");
    await click(".blog-theme-card__button.activate");
    await click(".dialog-footer .btn-primary");

    assert.dom(".blog-theme-card").hasClass("--active");
    assert.strictEqual(currentURL(), "/admin/features/themes/blog-themes");
    assert.verifySteps(["list", "activate", "list"]);
  });

  test("links to the editor and the live blog from the header", async function (assert) {
    await visit("/admin/plugins/blog/themes");
    assert
      .dom(".d-page-header__actions .btn-primary")
      .hasText("Go to editor", "the editor is the primary action");
    assert
      .dom(".d-page-header__actions a.btn-default")
      .hasText("View blog")
      .hasAttribute("href", "https://blog.example.com", "the blog is linked")
      .hasAttribute("target", "_blank", "the blog opens in a new tab");
  });

  test("saves a draft without activation and blocks activating unsaved edits", async function (assert) {
    pretender.put("/admin/plugins/blog/themes/candidate.json", (request) => {
      const values = new URLSearchParams(request.requestBody);
      assert.strictEqual(
        values.get("theme[css]"),
        ".blog { font-size: 18px; }",
        "CSS reaches the draft endpoint"
      );
      assert.strictEqual(
        values.get("theme[javascript]"),
        "window.demo = true;",
        "JavaScript reaches the draft endpoint"
      );
      assert.strictEqual(
        values.get("theme[description]"),
        "For the spring relaunch",
        "the description reaches the draft endpoint"
      );
      draft = { ...draft, revision: 2 };
      return response(draft);
    });
    await visit("/admin/plugins/blog/themes/candidate/edit");
    const form = formKit(".blog-theme-editor__form");
    await form.field("description").fillIn("For the spring relaunch");
    await form.field("css").fillIn(".blog { font-size: 18px; }");
    await click(".blog-theme-editor__javascript summary");
    await form.field("javascript").fillIn("window.demo = true;");
    await form.submit();
    assert
      .dom(".blog-theme-editor__preview-draft")
      .isNotDisabled("a saved draft can be previewed");
    await formKit(".blog-theme-editor__form").field("name").fillIn("Unsaved");
    assert
      .dom(".blog-theme-editor__activate")
      .isDisabled("unsaved edits cannot be activated");
    assert
      .dom(".blog-theme-editor")
      .includesText(
        "Save your changes before activating this draft",
        "unsaved edits are called out before activating"
      );
  });

  test("edits Liquid templates as a saved draft without activating them", async function (assert) {
    pretender.put("/admin/plugins/blog/themes/candidate.json", (request) => {
      const values = new URLSearchParams(request.requestBody);
      assert.strictEqual(
        values.get("theme[template_index]"),
        "<h1>{{ site.title }}</h1>",
        "Liquid is sent unchanged to the draft endpoint"
      );
      draft = {
        ...draft,
        revision: 2,
        template_index: values.get("theme[template_index]"),
      };
      return response(draft);
    });
    await visit("/admin/plugins/blog/themes/candidate/edit");
    assert
      .dom('[data-authoring-tab="design"]')
      .hasAttribute(
        "aria-current",
        "true",
        "the design fields are the default tab"
      );
    await click('[data-authoring-tab="template_index"]');
    assert
      .dom('[data-authoring-tab="template_index"]')
      .hasAttribute("aria-current", "true", "each template is its own tab");
    assert
      .dom('[data-authoring-tab="design"]')
      .doesNotHaveAttribute("aria-current");
    await click(".blog-theme-editor__customize");
    const form = formKit(".blog-theme-editor__form");
    await fillInCodeEditor(
      '[data-name="template_index"]',
      "<h1>{{ site.title }}</h1>"
    );
    assert
      .dom(".blog-theme-editor__activate")
      .isDisabled("unsaved template edits cannot be activated");
    await form.submit();
    assert
      .dom(".blog-theme-editor__preview-draft")
      .isNotDisabled("the saved template can be previewed before activation");
  });

  test("customizes one effective template, inserts a variable, and restores its default", async function (assert) {
    await visit("/admin/plugins/blog/themes/candidate/edit");
    await click('[data-authoring-tab="template_layout"]');
    assert
      .dom(".blog-theme-editor__builtin code")
      .includesText(
        "site.title",
        "the effective default is visible before editing"
      );
    await click(".blog-theme-editor__customize");
    assert.true(
      codeEditorValue('[data-name="template_layout"]').includes("site.title"),
      "customizing starts with visible working source"
    );
    assert
      .dom('[data-name="template_index"]')
      .doesNotExist("other templates are not stacked below it");

    await fillInCodeEditor(
      '[data-name="template_layout"]',
      "<main>Unsaved author edits</main>"
    );
    const editor = find(".blog-theme-editor__template-control");
    const view = codeEditorView('[data-name="template_layout"]');
    const insertVariable = async (name) => {
      await click(".blog-theme-editor__variables");
      await fillControl('input[aria-label="Find a variable"]', name);
      await click(".blog-theme-variables__insert");
    };

    await insertVariable("site.title");
    assert.strictEqual(
      codeEditorValue('[data-name="template_layout"]'),
      "<main>Unsaved author edits</main>\n{{ site.title }}",
      "before the author places the cursor, the snippet goes at the end"
    );

    await fillInCodeEditor(
      '[data-name="template_layout"]',
      "<main>Unsaved author edits</main>"
    );
    view.dispatch({
      selection: { anchor: "<main>".length },
      userEvent: "select.pointer",
    });

    await click(".blog-theme-editor__variables");
    assert
      .dom(".blog-theme-variables")
      .exists("the variable reference opens in a modal");
    await fillControl(
      'input[aria-label="Find a variable"]',
      "article.body_html"
    );
    assert
      .dom(".blog-theme-variables__item")
      .exists({ count: 1 }, "the reference can be filtered");
    assert
      .dom(".blog-theme-variables__item")
      .includesText("Trusted HTML", "trusted fragments are identified");
    await click(".blog-theme-variables__insert");
    assert
      .dom(".blog-theme-variables")
      .doesNotExist("inserting a snippet closes the reference");
    assert.strictEqual(
      codeEditorValue('[data-name="template_layout"]'),
      "<main>{{ article.body_html }}Unsaved author edits</main>",
      "the snippet lands at the cursor and keeps the author's changes"
    );
    assert.strictEqual(
      find(".blog-theme-editor__template-control"),
      editor,
      "programmatic changes update the existing editor without remounting"
    );

    await click('[data-authoring-tab="design"]');
    await click('[data-authoring-tab="template_layout"]');
    assert.true(
      codeEditorValue('[data-name="template_layout"]').includes(
        "article.body_html"
      ),
      "FormKit retains the snippet across tab changes"
    );

    const remounted = codeEditorView('[data-name="template_layout"]');
    assert.notStrictEqual(remounted, view, "the template editor was remounted");
    const previous = remounted.state.doc.toString();
    await insertVariable("site.title");
    assert.strictEqual(
      remounted.state.doc.toString(),
      `${previous}\n{{ site.title }}`,
      "insertion targets the new editor and appends until its cursor is placed"
    );
    assert.false(
      view.state.doc.toString().includes("site.title"),
      "the destroyed editor is no longer used"
    );

    await click(".blog-theme-editor__restore-default");
    await click(".dialog-footer .btn-primary");
    assert
      .dom(".blog-theme-editor__builtin code")
      .exists("restoring returns to the visible built-in template");
    assert
      .dom('[data-name="template_layout"]')
      .doesNotExist(
        "the override is removed rather than replaced with a hidden copy"
      );
  });

  test("completes template variables, their properties, and the allowed filters", async function (assert) {
    pretender.get("/admin/plugins/blog/theme-authoring.json", () =>
      response({
        templates: { template_layout: "<main></main>" },
        articles: [{ id: 1, title: "Published sample" }],
        variables: {
          site: { title: "Example blog" },
          article: { title: "Published sample", body_html: "<p>Body</p>" },
          articles: [{ title: "Published sample" }],
          related_articles: [{ title: "Related sample" }],
          labels: { read_more: "Read more", posted: "Posted %{date}" },
        },
        tags: ["for", "if", "raw"],
        filters: ["h", "upcase"],
      })
    );

    await visit("/admin/plugins/blog/themes/candidate/edit");
    await click('[data-authoring-tab="template_layout"]');
    await click(".blog-theme-editor__customize");
    await waitFor(
      ".blog-theme-editor__template-control .cm-content span[class]"
    );
    const view = codeEditorView('[data-name="template_layout"]');

    assert.deepEqual(
      await typeAndComplete(view, "{{ si", "site"),
      ["site"],
      "top-level variables"
    );
    await typeAndComplete(view, "{{ content", "content_html");
    assert
      .dom(".cm-tooltip-autocomplete .cm-completionDetail")
      .doesNotExist("strings carry no trust badge, even with an HTML name");

    const articleProperties = await typeAndComplete(
      view,
      "{{ article.",
      "body_html"
    );
    assert.true(articleProperties.includes("title"), "properties by path");

    assert.deepEqual(
      await typeAndComplete(view, "{{ articles.first.", "title"),
      ["title"],
      "list elements resolve through first"
    );
    assert.deepEqual(
      await typeAndComplete(view, "{{ rel", "related_articles"),
      ["related_articles"],
      "the articles related to the one on the page"
    );

    assert.deepEqual(
      await typeAndComplete(view, "{{ labels.", "read_more"),
      ["read_more"],
      "labels that need arguments are left out"
    );
    await typeAndComplete(
      view,
      "{% assign when = labels.posted %}{{ wh",
      "when"
    );

    assert.deepEqual(
      await typeAndComplete(view, "{{ site.title | h", "h"),
      ["h"],
      "filters the server allows beyond the standard list"
    );
    assert.deepEqual(
      await typeAndComplete(view, "{{ site.title | u", "upcase"),
      ["upcase"],
      "and only those"
    );

    assert.false(
      (await typeAndComplete(view, "{% en", "endif")).includes("render"),
      "only the tags the server allows"
    );
  });

  test("offers no tags while the renderer's list is unavailable", async function (assert) {
    draft.template_layout = "<main></main>";
    pretender.get("/admin/plugins/blog/theme-authoring.json", () =>
      response(500, {})
    );

    await visit("/admin/plugins/blog/themes/candidate/edit");
    await click('[data-authoring-tab="template_layout"]');
    await waitFor(
      ".blog-theme-editor__template-control .cm-content span[class]"
    );
    const target = '[data-name="template_layout"]';
    const view = codeEditorView(target);

    await fillInCodeEditor(target, "{{ ");
    assert.deepEqual(
      await codeEditorCompletions(view),
      ["content_html"],
      "the template's variables still complete"
    );
    await fillInCodeEditor(target, "{% en");
    assert.deepEqual(
      await codeEditorCompletions(view),
      [],
      "standard Liquid would offer tags the renderer rejects"
    );
  });

  test("lists a theme's fonts and images, and previews unsaved changes with them", async function (assert) {
    draft.assets = ["fonts/body.woff2", "logo.png"];
    let previewedTheme;
    pretender.post(
      "/admin/plugins/blog/theme-authoring/preview.json",
      (request) => {
        previewedTheme = new URLSearchParams(request.requestBody).get(
          "theme_id"
        );
        return response({ url: "about:blank#preview" });
      }
    );

    await visit("/admin/plugins/blog/themes/candidate/edit");

    assert
      .dom(".blog-theme-editor__assets li")
      .exists({ count: 2 }, "each file is listed");
    assert
      .dom(".blog-theme-editor__assets li:first-child")
      .hasText("assets/fonts/body.woff2");

    await click(".blog-theme-editor__preview-draft");

    assert.strictEqual(
      previewedTheme,
      "candidate",
      "the preview names the draft whose files it needs"
    );
  });

  test("previews unsaved changes in a modal without saving or activating", async function (assert) {
    const previewedPages = [];
    pretender.post(
      "/admin/plugins/blog/theme-authoring/preview.json",
      (request) => {
        const values = new URLSearchParams(request.requestBody);
        previewedPages.push(values.get("page"));
        assert.strictEqual(
          values.get("theme[css]"),
          ".blog { color: blue; }",
          "design edits survive unmounting their tab"
        );
        assert.strictEqual(
          values.get("theme[template_index]"),
          "<h1>Unsaved preview</h1>",
          "preview includes unsaved template changes"
        );
        assert.strictEqual(
          values.get("article_id"),
          "1",
          "the selected public article is used"
        );
        return response({
          url: `about:blank#preview-${previewedPages.length}`,
        });
      }
    );
    await visit("/admin/plugins/blog/themes/candidate/edit");
    await formKit(".blog-theme-editor__form")
      .field("css")
      .fillIn(".blog { color: blue; }");
    await click('[data-authoring-tab="template_index"]');
    await click(".blog-theme-editor__customize");
    await fillInCodeEditor(
      '[data-name="template_index"]',
      "<h1>Unsaved preview</h1>"
    );
    await click(".blog-theme-editor__preview-draft");
    assert
      .dom('select[aria-label="Sample published article"]')
      .doesNotExist(
        "the sample article selector is hidden for homepage previews"
      );
    assert
      .dom(".blog-theme-preview__frame")
      .hasAttribute(
        "src",
        "about:blank#preview-1",
        "the working snapshot is displayed"
      );
    assert
      .dom(".blog-theme-editor__activate")
      .isDisabled("previewing does not commit unsaved changes");

    await fillControl('select[aria-label="Page to preview"]', "article");
    assert
      .dom('select[aria-label="Sample published article"]')
      .hasValue("1", "article previews select the available published article");
    assert
      .dom(".blog-theme-preview__frame")
      .hasAttribute(
        "src",
        "about:blank#preview-2",
        "picking another page re-previews it without a refresh button"
      );
    await fillControl('select[aria-label="Preview size"]', "mobile");
    assert
      .dom(".blog-theme-preview__frame")
      .hasAttribute(
        "data-size",
        "mobile",
        "mobile preview has its own viewport"
      );

    await fillControl('select[aria-label="Page to preview"]', "page");
    assert
      .dom(".blog-theme-preview__empty")
      .hasText(
        "Page previews need a published standalone page.",
        "a page preview explains that it needs a published page"
      );

    assert.deepEqual(
      previewedPages,
      ["index", "article"],
      "the preview follows the edited template, then the page picked in the modal"
    );

    await click(".d-modal__footer .btn");
    assert
      .dom(".blog-theme-preview")
      .doesNotExist("closing returns to the editor");
    assert.true(
      codeEditorValue('[data-name="template_index"]').includes(
        "Unsaved preview"
      ),
      "template edits survive previewing"
    );
  });

  test("explains that article previews need a published article", async function (assert) {
    let previews = 0;
    pretender.get("/admin/plugins/blog/theme-authoring.json", () =>
      response({
        templates: { template_article: "<h1>{{ site.title }}</h1>" },
        articles: [],
        variables: { site: { title: "Example blog" } },
      })
    );
    pretender.post("/admin/plugins/blog/theme-authoring/preview.json", () => {
      previews++;
      return response({ url: "about:blank#preview" });
    });

    await visit("/admin/plugins/blog/themes/candidate/edit");
    await click('[data-authoring-tab="template_article"]');
    await click(".blog-theme-editor__preview-draft");
    assert
      .dom(".blog-theme-preview__frame")
      .exists("without a published article the homepage stands in");
    assert
      .dom('select[aria-label="Sample published article"]')
      .doesNotExist("homepage previews do not need a sample article");

    await fillControl('select[aria-label="Page to preview"]', "article");
    assert
      .dom('select[aria-label="Sample published article"]')
      .isDisabled(
        "the selector is disabled when there are no published articles"
      );
    assert
      .dom('select[aria-label="Sample published article"] option:checked')
      .hasText(
        "No published articles",
        "the empty selector explains why it is unavailable"
      );
    assert
      .dom(".blog-theme-preview__empty")
      .includesText(
        "Article previews need a published article",
        "the article page explains what it needs"
      );
    assert.strictEqual(previews, 1, "no preview is requested for that page");

    await fillControl('select[aria-label="Page to preview"]', "index");
    assert
      .dom('select[aria-label="Sample published article"]')
      .doesNotExist("the article selector is hidden again on the homepage");
  });

  test("marks customized templates on their tab and names the state above the editor", async function (assert) {
    await visit("/admin/plugins/blog/themes/candidate/edit");
    assert
      .dom(".blog-theme-editor__tabs .nav-pills > li")
      .exists({ count: 7 }, "design and every template have a tab");
    assert
      .dom(".blog-theme-editor__state")
      .doesNotExist("the design tab needs no template state");

    await click('[data-authoring-tab="template_about"]');
    assert
      .dom(".blog-theme-editor__state")
      .includesText(
        "Built-in template",
        "an untouched template is named as built-in"
      );
    assert
      .dom('[data-authoring-tab="template_about"] .blog-theme-editor__marker')
      .doesNotExist("built-in tabs carry no marker");

    await click(".blog-theme-editor__customize");
    assert
      .dom(".blog-theme-editor__state")
      .includesText("Custom template", "the state follows the override");
    assert
      .dom('[data-authoring-tab="template_about"] .blog-theme-editor__marker')
      .exists("a customized template is marked on its tab");
    assert
      .dom('[data-authoring-tab="design"] .blog-theme-editor__marker')
      .doesNotExist("the design tab is never marked");

    await click('[data-authoring-tab="template_layout"]');
    assert
      .dom(".blog-theme-editor__state")
      .includesText("Built-in template", "switching tabs switches the state");
    assert
      .dom('[data-authoring-tab="template_about"] .blog-theme-editor__marker')
      .exists("the marker stays on the customized tab");
  });

  test("activates a saved draft only after confirmation", async function (assert) {
    pretender.post(
      "/admin/plugins/blog/themes/candidate/activate.json",
      (request) => {
        assert.strictEqual(
          new URLSearchParams(request.requestBody).get("revision"),
          "1",
          "the reviewed revision is activated"
        );
        assert.step("activated");
        return response(draft);
      }
    );
    await visit("/admin/plugins/blog/themes/candidate/edit");
    await click(".blog-theme-editor__activate");
    assert.verifySteps([], "opening confirmation makes no changes");
    await click(".dialog-footer .btn-primary");
    assert.verifySteps(["activated"], "confirmation activates the draft");
  });

  test("creates a theme on its own page then opens the persisted editor", async function (assert) {
    pretender.post("/admin/plugins/blog/themes.json", () => response(draft));
    await visit("/admin/plugins/blog/themes/new");
    assert
      .dom(".blog-themes")
      .doesNotExist("new theme creation has no list alongside it");
    await formKit(".blog-theme-editor__form").field("name").fillIn("Candidate");
    await formKit(".blog-theme-editor__form").submit();
    assert.strictEqual(
      currentURL(),
      "/admin/plugins/blog/themes/candidate/edit",
      "save opens the persisted theme without a dirty-form prompt"
    );
  });

  test("offers Import and exports only saved themes", async function (assert) {
    await visit("/admin/plugins/blog/themes");
    assert
      .dom(".d-page-subheader .btn-default")
      .hasText("Import", "the list offers a general import action");

    await visit("/admin/plugins/blog/themes/candidate/edit");
    assert
      .dom(".blog-theme-editor__export")
      .hasAttribute(
        "href",
        "/admin/plugins/blog/themes/candidate/export",
        "exports the saved draft"
      )
      .hasAttribute("download", "", "downloads rather than navigating");

    const event = {
      target: find(".blog-theme-editor__export"),
      preventDefault: sinon.spy(),
    };
    interceptClick(event);
    assert.false(
      event.preventDefault.called,
      "the client router leaves the download to the browser"
    );

    await visit("/admin/plugins/blog/themes/new");
    assert
      .dom(".blog-theme-editor__export")
      .doesNotExist("a theme must be saved before it can be exported");
  });

  test("imports a ZIP file and opens the imported draft", async function (assert) {
    const file = new File(["theme archive"], "theme.zip", {
      type: "application/zip",
    });
    pretender.post("/admin/plugins/blog/themes/import.json", (request) => {
      assert.strictEqual(
        request.requestBody.get("file"),
        file,
        "the archive is sent as multipart form data"
      );
      assert.false(
        request.requestBody.has("repository"),
        "no Git source is sent"
      );
      return response(draft);
    });

    await visit("/admin/plugins/blog/themes/import/new");
    await click('input[type="radio"][value="file"]');
    assert.dom('[name="repository"]').doesNotExist("Git fields are hidden");
    assert
      .dom(".blog-theme-import .pick-files-button button")
      .isVisible("a visible button opens the file picker")
      .hasText("Choose ZIP file", "the picker describes the supported format");

    const fileInput = find('.blog-theme-import input[type="file"]');
    const openPicker = sinon.stub(fileInput, "click");
    try {
      await click(".blog-theme-import .pick-files-button button");
      assert.true(
        openPicker.calledOnce,
        "the button opens the system file picker"
      );
    } finally {
      openPicker.restore();
    }

    await triggerEvent('.blog-theme-import input[type="file"]', "change", {
      files: [file],
    });
    assert
      .dom(".blog-theme-import__filename")
      .hasText(
        "theme.zip",
        "the selected filename is visible before importing"
      );
    await formKit(".blog-theme-import__form").submit();

    assert.strictEqual(
      currentURL(),
      "/admin/plugins/blog/themes/candidate/edit",
      "import opens the new draft"
    );
  });

  test("imports Git on a separate page and opens the imported draft", async function (assert) {
    pretender.post("/admin/plugins/blog/themes/import.json", (request) => {
      const values = new URLSearchParams(request.requestBody);
      assert.strictEqual(
        values.get("repository"),
        "https://github.com/example/theme",
        "the source URL is submitted"
      );
      draft = {
        ...draft,
        source: {
          repository: values.get("repository"),
          branch: "design",
          commit: "abc123",
        },
      };
      return response(draft);
    });
    await visit("/admin/plugins/blog/themes/import/new");
    assert
      .dom(".blog-theme-editor__form")
      .doesNotExist("import is not mixed with theme editing");
    const form = formKit(".blog-theme-import__form");
    await form.field("repository").fillIn("https://github.com/example/theme");
    await form.field("branch").fillIn("design");
    await form.submit();
    assert.strictEqual(
      currentURL(),
      "/admin/plugins/blog/themes/candidate/edit",
      "import opens the focused editor"
    );
    assert
      .dom(".blog-theme-editor__source")
      .includesText("abc123", "the source is retained in its own disclosure");
  });

  test("warns before leaving a theme with unsaved changes", async function (assert) {
    await visit("/admin/plugins/blog/themes/candidate/edit");
    await formKit(".blog-theme-editor__form")
      .field("name")
      .fillIn("Unsaved name");
    await click('a[href="/admin/plugins/blog/themes"]');
    assert
      .dom(".dialog-body")
      .exists("FormKit asks before discarding theme edits");
    assert
      .dom(".blog-theme-editor__form")
      .exists("the editor remains until navigation is confirmed");
    await click(".dialog-footer .btn-primary");
    assert.strictEqual(
      currentURL(),
      "/admin/plugins/blog/themes",
      "confirmation returns to the list"
    );
  });

  test("theme covers show a shared specimen and the saved palette", async function (assert) {
    await visit("/admin/plugins/blog/themes");

    assert
      .dom(".blog-theme-thumbnail__headline")
      .hasText("Stay curious.", "the cover shows readable sample typography");
    assert
      .dom(".blog-theme-thumbnail__excerpt")
      .hasText(
        "Notes on making things, staying curious, and finding meaning in the everyday.",
        "the cover includes a sample excerpt"
      );
    assert
      .dom(".blog-theme-thumbnail__caption")
      .hasText("Theme palette", "the cover identifies its palette specimen");
    const style = find(".blog-theme-thumbnail").style;
    assert.strictEqual(
      style.getPropertyValue("--blog-theme-paper").trim(),
      "#f5f0e6",
      "the cover uses the saved paper color"
    );
    assert.strictEqual(
      style.getPropertyValue("--blog-theme-ink").trim(),
      "#19382d",
      "the cover uses the saved ink color"
    );
    assert.strictEqual(
      style.getPropertyValue("--blog-theme-accent").trim(),
      "#d64b2a",
      "the cover uses the saved accent color"
    );
    assert
      .dom(".blog-theme-thumbnail__swatch")
      .exists({ count: 3 }, "all three palette colors have swatches");
  });

  test("theme covers fall back safely for missing or invalid colors", async function (assert) {
    draft.paper_color = null;
    draft.ink_color = "invalid";
    draft.accent_color = "abcdef; background: url(https://example.com/image)";

    await visit("/admin/plugins/blog/themes");

    const style = find(".blog-theme-thumbnail").style;
    for (const [name, fallback] of [
      ["paper", "secondary"],
      ["ink", "primary"],
      ["accent", "tertiary"],
    ]) {
      assert.strictEqual(
        style.getPropertyValue(`--blog-theme-${name}`).trim(),
        `var(--${fallback})`,
        `invalid ${name} falls back to the admin palette`
      );
    }
    assert.strictEqual(
      style.length,
      3,
      "invalid colors cannot inject declarations"
    );
  });

  test("lists each design as a card with its palette, state, and actions", async function (assert) {
    const imported = {
      ...draft,
      source: {
        repository: "https://example.com/blog-theme.git",
        branch: "main",
        commit: "abc1234",
      },
      locally_modified: true,
      description: "A candidate for the relaunch.",
    };
    pretender.get("/admin/plugins/blog/themes.json", () =>
      response({ themes: [active, imported], active })
    );

    await visit("/admin/plugins/blog/themes");
    assert.dom(".theme-card").exists({ count: 2 }, "each design is a card");
    assert
      .dom(`.theme-card[data-theme-id="live"] .blog-theme-thumbnail`)
      .exists("cards show a preview built from the theme palette");
    assert
      .dom(`.theme-card[data-theme-id="live"] .theme-card__badge`)
      .includesText("Active", "the live design is badged");
    assert
      .dom(`.theme-card[data-theme-id="candidate"] .theme-card__badge`)
      .includesText("Local edits", "local Git edits are badged");
    assert
      .dom(`.theme-card[data-theme-id="live"] .theme-card__description`)
      .includesText("Draft revision 2", "the card names the saved revision");
    assert
      .dom(`.theme-card[data-theme-id="candidate"]`)
      .includesText(
        "A candidate for the relaunch.",
        "a described theme shows its description"
      )
      .doesNotIncludeText(
        "Draft revision",
        "the description takes the revision's place"
      );
    await click(
      `.theme-card[data-theme-id="candidate"] .theme-card__footer-menu`
    );
    assert
      .dom(
        '[data-identifier="blog-theme-actions-candidate"] .blog-theme-card__button'
      )
      .exists(
        { count: 5 },
        "a Git design offers activate, pull, preview, export, and delete"
      );
    assert
      .dom(
        '[data-identifier="blog-theme-actions-candidate"] .d-icon-cloud-arrow-down'
      )
      .exists("its Git source can be pulled");
    assert
      .dom('[data-identifier="blog-theme-actions-candidate"] .preview')
      .hasAttribute(
        "href",
        draft.preview_url,
        "the saved revision can be previewed without activating it"
      );

    const exportLink = find(
      '[data-identifier="blog-theme-actions-candidate"] .export'
    );
    assert
      .dom(exportLink)
      .hasAttribute(
        "href",
        "/admin/plugins/blog/themes/candidate/export",
        "the saved draft can be exported from its card"
      );
    const event = { target: exportLink, preventDefault: sinon.spy() };
    interceptClick(event);
    assert.false(
      event.preventDefault.called,
      "the client router leaves the download to the browser"
    );

    await click(`.theme-card[data-theme-id="live"] .theme-card__footer-menu`);
    assert
      .dom(
        '[data-identifier="blog-theme-actions-live"] .blog-theme-card__button'
      )
      .exists({ count: 4 }, "a design without a Git source cannot be pulled");
    assert
      .dom('[data-identifier="blog-theme-actions-live"] .preview')
      .exists("the live design keeps a useful action");
    assert
      .dom(
        '[data-identifier="blog-theme-actions-live"] .d-icon-cloud-arrow-down'
      )
      .doesNotExist("its menu has no pull item");
    assert
      .dom('[data-identifier="blog-theme-actions-live"] .d-icon-play')
      .exists("activation stays available");
    assert
      .dom(`.theme-card[data-theme-id="live"] .theme-card__footer-menu`)
      .exists("the menu belongs to the card it was opened from");
  });

  // parity: plugin-blog.themes.list.delete
  test("deletes a design from its card once confirmed", async function (assert) {
    let themes = [active, draft];
    pretender.get("/admin/plugins/blog/themes.json", () =>
      response({ themes, active })
    );
    pretender.delete("/admin/plugins/blog/themes/candidate.json", (request) => {
      const values = new URLSearchParams(request.requestBody);
      assert.step(`delete revision ${values.get("revision")}`);
      themes = [active];
      return response({});
    });

    await visit("/admin/plugins/blog/themes");
    await click('[data-theme-id="candidate"] .theme-card__footer-menu');
    await click(".blog-theme-card__button.--danger");
    assert.dom(".dialog-body").includesText("Candidate");
    assert.verifySteps([], "waits for the answer");

    await click(".dialog-footer .btn-primary");
    assert.verifySteps(["delete revision 1"]);
    assert.dom('[data-theme-id="candidate"]').doesNotExist();
    assert.dom('[data-theme-id="live"]').exists();
  });

  // parity: plugin-blog.themes.list.delete-refused
  test("keeps a design the server refused to delete", async function (assert) {
    pretender.delete("/admin/plugins/blog/themes/candidate.json", () =>
      response(422, { errors: ["Another blog uses this theme"] })
    );

    await visit("/admin/plugins/blog/themes");
    await click('[data-theme-id="candidate"] .theme-card__footer-menu');
    await click(".blog-theme-card__button.--danger");
    await click(".dialog-footer .btn-primary");

    assert.dom(".dialog-body").includesText("Another blog uses this theme");
    assert.dom('[data-theme-id="candidate"]').exists();
  });

  test("locks making and changing themes when the site may not use custom themes", async function (assert) {
    this.siteSettings.blog_custom_themes_enabled = false;
    const preset = { ...draft, id: "default", name: "Default", preset: true };
    const imported = {
      ...draft,
      source: { repository: "https://example.com/blog-theme.git" },
    };
    pretender.get("/admin/plugins/blog/themes.json", () =>
      response({ themes: [preset, imported], active: preset })
    );

    await visit("/admin/plugins/blog/themes");

    assert
      .dom(".blog-themes .d-page-subheader .btn-primary")
      .isDisabled("New theme is locked");
    assert
      .dom(".blog-themes .d-page-subheader .btn-default")
      .isDisabled("Import is locked");
    assert
      .dom('.theme-card[data-theme-id="default"] .customize')
      .isDisabled("a built-in design cannot be customized");
    assert
      .dom('.theme-card[data-theme-id="candidate"] .edit')
      .isDisabled("a custom theme cannot be edited");

    await click(
      '.theme-card[data-theme-id="candidate"] .theme-card__footer-menu'
    );
    const menu = '[data-identifier="blog-theme-actions-candidate"]';
    assert
      .dom(`${menu} .activate`)
      .isDisabled("a custom theme cannot be activated");
    assert.dom(`${menu} .pull`).isDisabled("nor pulled");
    assert
      .dom(`${menu} .export`)
      .hasAttribute(
        "href",
        "/admin/plugins/blog/themes/candidate/export",
        "it can still be exported"
      );
    assert.dom(`${menu} .--danger`).isEnabled("and deleted");

    await click(
      '.theme-card[data-theme-id="default"] .theme-card__footer-menu'
    );
    assert
      .dom('[data-identifier="blog-theme-actions-default"] .activate')
      .isDisabled("the built-in design in use needs no activating");
  });

  test("shows presets as read-only cards that can be customized", async function (assert) {
    const builtIn = {
      ...active,
      id: "default",
      name: "Default",
      revision: 1,
      preset: true,
    };
    const bundled = {
      ...active,
      id: "discourse-blog",
      name: "Discourse Blog",
      revision: 1,
      preset: true,
      description: "Rounded cards on a soft lavender canvas.",
      accent_color: "795ee8",
    };
    pretender.get("/admin/plugins/blog/themes.json", () =>
      response({ themes: [builtIn, bundled, draft], active: builtIn })
    );

    await visit("/admin/plugins/blog/themes");
    assert
      .dom(".theme-card")
      .exists({ count: 3 }, "presets are listed with saved drafts");
    assert
      .dom(`.theme-card[data-theme-id="default"]`)
      .hasClass("--active", "the built-in design is marked active");
    assert
      .dom(`.theme-card[data-theme-id="default"] .theme-card__badge`)
      .includesText("Active");
    assert
      .dom(`.theme-card[data-theme-id="discourse-blog"]`)
      .includesText(
        "Rounded cards on a soft lavender canvas.",
        "a preset shows its own description"
      );
    assert
      .dom(
        `.theme-card[data-theme-id="discourse-blog"] .theme-card__description`
      )
      .doesNotExist("a described preset needs no generic line");
    assert
      .dom(`.theme-card[data-theme-id="default"] .theme-card__description`)
      .includesText(
        "Included with the blog",
        "an undescribed preset falls back to a generic line"
      );
    assert
      .dom(`.theme-card[data-theme-id="discourse-blog"] .edit`)
      .doesNotExist("presets cannot be edited in place");

    await click(
      `.theme-card[data-theme-id="discourse-blog"] .theme-card__footer-menu`
    );
    assert
      .dom(
        '[data-identifier="blog-theme-actions-discourse-blog"] .blog-theme-card__button'
      )
      .exists({ count: 2 }, "a preset offers only activate and preview");
    assert
      .dom('[data-identifier="blog-theme-actions-discourse-blog"] .--danger')
      .doesNotExist("presets cannot be deleted");

    await click(`.theme-card[data-theme-id="discourse-blog"] .customize`);
    assert.strictEqual(
      currentURL(),
      "/admin/plugins/blog/themes/new?from=discourse-blog"
    );
    assert
      .form(".blog-theme-editor__form")
      .field("name")
      .hasValue(
        "Discourse Blog (custom)",
        "the copy is named after the preset"
      );
    assert
      .form(".blog-theme-editor__form")
      .field("accent_color")
      .hasValue("795ee8", "the copy starts from the preset's design");
  });

  test("New theme starts from Default after customizing another theme", async function (assert) {
    const builtIn = {
      ...active,
      id: "default",
      name: "Default",
      revision: 1,
      preset: true,
    };
    const bundled = {
      ...builtIn,
      id: "discourse-blog",
      name: "Discourse Blog",
    };
    pretender.get("/admin/plugins/blog/themes.json", () =>
      response({ themes: [builtIn, bundled], active: builtIn })
    );

    await visit("/admin/plugins/blog/themes");
    await click(`.theme-card[data-theme-id="discourse-blog"] .customize`);
    await click('a[href="/admin/plugins/blog/themes"]');
    await click(".d-page-subheader .btn-primary");

    assert.strictEqual(
      currentURL(),
      "/admin/plugins/blog/themes/new",
      "the previous starting point does not stick"
    );
    assert.dom("#blog-theme-start-from").hasValue("default");
  });

  test("new themes start from a chosen theme, Default unless picked", async function (assert) {
    const builtIn = {
      ...active,
      id: "default",
      name: "Default",
      revision: 1,
      preset: true,
    };
    const bundled = {
      ...builtIn,
      id: "discourse-blog",
      name: "Discourse Blog",
      accent_color: "795ee8",
    };
    pretender.get("/admin/plugins/blog/themes.json", () =>
      response({
        themes: [builtIn, bundled, { ...draft, accent_color: "112233" }],
        active: draft,
      })
    );

    await visit("/admin/plugins/blog/themes/new");
    assert
      .dom("#blog-theme-start-from")
      .hasValue("default", "the built-in design is the default start");
    assert
      .dom("#blog-theme-start-from optgroup")
      .exists({ count: 2 }, "included themes and saved drafts are grouped");
    assert
      .form(".blog-theme-editor__form")
      .field("name")
      .hasValue("New blog theme");

    await fillControl("#blog-theme-start-from", "discourse-blog");
    assert.strictEqual(
      currentURL(),
      "/admin/plugins/blog/themes/new?from=discourse-blog"
    );
    assert
      .form(".blog-theme-editor__form")
      .field("accent_color")
      .hasValue("795ee8", "the form starts over from the picked theme");

    await formKit(".blog-theme-editor__form").field("name").fillIn("Mine");
    await fillControl("#blog-theme-start-from", "candidate");
    assert.dom(".dialog-body").exists("unsaved edits are confirmed first");
    await click(".dialog-footer .btn-default");
    assert.strictEqual(
      currentURL(),
      "/admin/plugins/blog/themes/new?from=discourse-blog",
      "cancelling keeps the current start"
    );
    assert
      .dom("#blog-theme-start-from")
      .hasValue("discourse-blog", "the picker reverts");
    assert.form(".blog-theme-editor__form").field("name").hasValue("Mine");

    await fillControl("#blog-theme-start-from", "candidate");
    await click(".dialog-footer .btn-primary");
    assert.strictEqual(
      currentURL(),
      "/admin/plugins/blog/themes/new?from=candidate"
    );
    assert
      .form(".blog-theme-editor__form")
      .field("accent_color")
      .hasValue("112233", "a saved draft can be the starting point");
  });

  test("activating from a card confirms first and reloads the list", async function (assert) {
    let listLoads = 0;
    pretender.get("/admin/plugins/blog/themes.json", () => {
      listLoads++;
      return response({ themes: [active, draft], active });
    });
    pretender.post("/admin/plugins/blog/themes/candidate/activate.json", () => {
      assert.step("activated");
      return response(draft);
    });

    await visit("/admin/plugins/blog/themes");
    await click(
      `.theme-card[data-theme-id="candidate"] .theme-card__footer-menu`
    );
    const loadsBeforeActivating = listLoads;
    await click(
      '[data-identifier="blog-theme-actions-candidate"] .blog-theme-card__button:not([disabled])'
    );
    assert.verifySteps([], "opening the confirmation changes nothing");
    await click(".dialog-footer .btn-primary");
    assert.verifySteps(["activated"], "confirming activates the design");
    assert.true(
      listLoads > loadsBeforeActivating,
      "the list reloads after activating"
    );
  });

  test("pulling from a card refreshes the design and its badges", async function (assert) {
    let theme = {
      ...draft,
      source: {
        repository: "https://example.com/blog-theme.git",
        branch: "main",
        commit: "abc1234",
      },
      locally_modified: true,
    };
    pretender.get("/admin/plugins/blog/themes.json", () =>
      response({ themes: [active, theme], active })
    );
    pretender.post(
      "/admin/plugins/blog/themes/candidate/pull.json",
      (request) => {
        assert.strictEqual(
          new URLSearchParams(request.requestBody).get("revision"),
          "1",
          "the saved revision is pulled"
        );
        assert.step("pulled");
        theme = { ...theme, locally_modified: false, revision: 2 };
        return response(theme);
      }
    );

    await visit("/admin/plugins/blog/themes");
    assert
      .dom(`.theme-card[data-theme-id="candidate"] .theme-card__badge`)
      .includesText("Local edits", "local edits are flagged before pulling");

    await click(
      `.theme-card[data-theme-id="candidate"] .theme-card__footer-menu`
    );
    await click(
      '[data-identifier="blog-theme-actions-candidate"] .d-icon-cloud-arrow-down'
    );
    await click(".dialog-footer .btn-primary");
    assert.verifySteps(["pulled"], "confirming pulls the latest commit");
    assert
      .dom(`.theme-card[data-theme-id="candidate"] .theme-card__badge`)
      .doesNotExist("the badge clears once the list reloads");
  });

  test("preserves the old appearance URL as a redirect to themes", async function (assert) {
    await visit("/admin/plugins/blog/appearance");
    assert.strictEqual(
      currentURL(),
      "/admin/plugins/blog/themes",
      "old bookmarks open the themes index"
    );
  });
  test("previews with the new select controls", async function (assert) {
    this.siteSettings.enable_new_select_controls = true;
    pretender.post("/admin/plugins/blog/theme-authoring/preview.json", () =>
      response({ url: "about:blank#preview" })
    );

    await visit("/admin/plugins/blog/themes/candidate/edit");
    await click(".blog-theme-editor__preview-draft");

    const page = ".blog-theme-preview__page";
    assert
      .dom(dSelect(page).combobox())
      .hasAttribute("aria-label", "Page to preview");
    await dSelect(page).open();
    assert
      .dSelect(page)
      .hasOptions([
        "index",
        "archive",
        "article",
        "page",
        "about",
        "not_found",
      ]);
    await dSelect(page).select("article");

    assert
      .dSelect(".blog-theme-preview__article")
      .hasValue(1, "article previews select the published article");

    await dSelect(".blog-theme-preview__size").select("mobile");
    assert
      .dom(".blog-theme-preview__frame")
      .hasAttribute("data-size", "mobile");
  });

  test("the variable reference picks a sample article with the new select controls", async function (assert) {
    this.siteSettings.enable_new_select_controls = true;

    await visit("/admin/plugins/blog/themes/candidate/edit");
    await click('[data-authoring-tab="template_layout"]');
    await click(".blog-theme-editor__customize");
    await click(".blog-theme-editor__variables");

    const article = ".blog-theme-variables__article";
    assert
      .dom(dSelect(article).combobox())
      .hasAttribute("aria-label", "Sample published article");
    assert.dSelect(article).hasValue(1);
    await dSelect(article).open();
    assert.dSelect(article).hasOptionName("Published sample");
  });

  test("new themes start from a grouped theme list with the new select controls", async function (assert) {
    this.siteSettings.enable_new_select_controls = true;
    const builtIn = {
      ...active,
      id: "default",
      name: "Default",
      revision: 1,
      preset: true,
    };
    const bundled = {
      ...builtIn,
      id: "discourse-blog",
      name: "Discourse Blog",
    };
    pretender.get("/admin/plugins/blog/themes.json", () =>
      response({ themes: [builtIn, bundled, draft], active: draft })
    );

    await visit("/admin/plugins/blog/themes/new");

    const startFrom = ".blog-theme-editor__start-from .d-select";
    assert.dSelect(startFrom).hasValue("default");
    assert
      .dom(dSelect(startFrom).combobox())
      .hasAttribute(
        "aria-labelledby",
        new RegExp(`\\b${find(".blog-theme-editor__start-from label").id}\\b`)
      );

    await dSelect(startFrom).open();
    assert.strictEqual(
      dSelect(startFrom).groupHeaders().length,
      2,
      "included themes and saved drafts are grouped"
    );

    await dSelect(startFrom).select("discourse-blog");
    assert.strictEqual(
      currentURL(),
      "/admin/plugins/blog/themes/new?from=discourse-blog"
    );
  });
});

acceptance("Blog themes with several blogs", function (needs) {
  needs.user({ admin: true });
  needs.settings({ blog_enabled: true, blog_custom_themes_enabled: true });
  needs.site({
    blogs: [
      { id: 1, is_default: true, base_url: "https://blog.example.com" },
      {
        id: 2,
        is_default: false,
        base_url: "https://blog.example.com/blog/engineering",
      },
    ],
  });

  needs.pretender((server, helper) => {
    const theme = {
      id: "candidate",
      name: "Candidate",
      revision: 1,
      preview_url: "https://blog.example.com/?blog_theme_preview=signed",
      accent_color: "d64b2a",
      paper_color: "f5f0e6",
      ink_color: "19382d",
      css: "",
      javascript: "",
    };
    server.get("/admin/plugins/blog.json", () =>
      helper.response({
        id: "blog",
        name: "blog",
        humanized_name: "Blog",
        enabled: true,
        has_settings: true,
        admin_route: { use_new_show_route: true, location: "blog" },
      })
    );
    server.get("/admin/plugins/blog/theme-authoring.json", () =>
      helper.response({
        templates: {},
        articles: [],
        has_page: false,
        variables: { site: {}, article: {} },
      })
    );
    server.get("/admin/plugins/blog/themes/candidate.json", () =>
      helper.response({ theme, active: { id: "default" } })
    );
    server.get("/admin/plugins/blog/themes.json", () =>
      helper.response({ themes: [theme], active: { id: "default" }, blogs: [] })
    );
  });

  test("leaves activation to each blog's Theme tab", async function (assert) {
    await visit("/admin/plugins/blog/themes/candidate/edit");

    assert.dom(".blog-theme-editor__form").exists("the editor opens");
    assert
      .dom(".blog-theme-editor__activate")
      .doesNotExist("the editor does not pick one blog to activate on");
  });
});
