import {
  click,
  currentURL,
  fillIn,
  triggerEvent,
  visit,
} from "@ember/test-helpers";
import { test } from "qunit";
import pretender, {
  parsePostData,
  response,
} from "discourse/tests/helpers/create-pretender";
import { acceptance, createFile } from "discourse/tests/helpers/qunit-helpers";
import selectKit from "discourse/tests/helpers/select-kit-helper";
import dSelect from "discourse/tests/helpers/ui-kit/select/d-select-helper";
import { i18n } from "discourse-i18n";

acceptance("Admin - Themes - Install modal", function (needs) {
  needs.user();
  needs.pretender((server, helper) => {
    const themes = [
      {
        id: 42,
        name: "discourse-incomplete-theme",
        created_at: "2022-01-01T12:00:00.000Z",
        updated_at: "2022-01-01T12:00:00.000Z",
        component: false,
        color_scheme: null,
        user_selectable: false,
        remote_theme_id: 42,
        supported: true,
        description: null,
        enabled: true,
        child_themes: [],
        remote_theme: {
          id: 42,
          remote_url: "git@github.com:discourse/discourse-incomplete-theme.git",
          remote_version: null,
          local_version: null,
          commits_behind: null,
          branch: null,
          remote_updated_at: null,
          updated_at: "2022-01-01T12:00:00.000Z",
          last_error_text: null,
          is_git: true,
          license_url: null,
          about_url: null,
          authors: null,
          theme_version: null,
          minimum_discourse_version: null,
          maximum_discourse_version: null,
        },
      },
      {
        id: 43,
        name: "Graceful",
        created_at: "2022-01-01T12:00:00.000Z",
        updated_at: "2022-01-01T12:00:00.000Z",
        component: false,
        color_scheme: null,
        user_selectable: false,
        remote_theme_id: 43,
        supported: true,
        description: null,
        enabled: true,
        child_themes: [],
        remote_theme: {
          id: 43,
          remote_url: "https://github.com/discourse/graceful",
          remote_version: null,
          local_version: null,
          commits_behind: null,
          branch: null,
          remote_updated_at: null,
          updated_at: "2022-01-01T12:00:00.000Z",
          last_error_text: null,
          is_git: true,
          license_url: null,
          about_url: null,
          authors: null,
          theme_version: null,
          minimum_discourse_version: null,
          maximum_discourse_version: null,
        },
      },
    ];

    server.get("/admin/config/customize/themes", () => {
      return helper.response(200, { themes });
    });
  });

  // parity: themes.install.reset
  test("closing the modal resets the modal inputs", async function (assert) {
    const urlInput = ".install-theme-content .repo input";
    const branchInput = ".install-theme-content .branch input";
    const publicKey = ".install-theme-content .public-key textarea";

    const themeUrl = "git@github.com:discourse/discourse.git";
    await visit("/admin/config/customize/themes");

    await click(".d-page-subheader__actions .btn-primary");
    await click("#remote");
    await fillIn(urlInput, themeUrl);
    await click(".install-theme-content .inputs .advanced-repo");
    await fillIn(branchInput, "tests-passed");
    assert.dom(urlInput).hasValue(themeUrl, "url input is filled");
    assert.dom(branchInput).hasValue("tests-passed", "branch input is filled");
    assert.dom(publicKey).exists("shows public key");

    await click(".d-modal__footer .d-modal-cancel");

    await click(".d-page-subheader__actions .btn-primary");
    await click("#remote");
    await click(".install-theme-content .inputs .advanced-repo");
    assert.dom(urlInput).hasValue("", "url input is reset");
    assert.dom(branchInput).hasValue("", "branch input is reset");
    assert.dom(publicKey).doesNotExist("hide public key");
  });

  // parity: themes.install.ssh-key
  test("show public key for valid ssh theme urls", async function (assert) {
    const urlInput = ".install-theme-content .repo input";
    const publicKey = ".install-theme-content .public-key textarea";

    // Supports backlog repo ssh url format
    const themeUrl =
      "discourse@discourse.git.backlog.com:/TEST_THEME/test-theme.git";
    await visit("/admin/customize/themes");

    await click(".d-page-subheader__actions .btn-primary");
    await click("#remote");
    await fillIn(urlInput, themeUrl);
    await click(".install-theme-content .inputs .advanced-repo");
    assert.dom(urlInput).hasValue(themeUrl, "url input is filled");
    assert.dom(publicKey).exists("shows public key");

    // Supports AWS CodeCommit style repo URLs
    await fillIn(
      urlInput,
      "ssh://someID@git-codecommit.us-west-2.amazonaws.com/v1/repos/test-repo.git"
    );
    assert.dom(publicKey).exists("shows public key");

    await fillIn(urlInput, "https://github.com/discourse/discourse.git");
    assert
      .dom(publicKey)
      .doesNotExist("does not show public key for https urls");

    await fillIn(urlInput, "git@github.com:discourse/discourse.git");
    assert.dom(publicKey).exists("shows public key for valid github repo url");

    await fillIn(urlInput, "git@github.com:discourse/discourse");
    assert.dom(publicKey).exists("shows public key for valid github repo url");

    await fillIn(urlInput, "git@github.com/discourse/discourse");
    assert
      .dom(publicKey)
      .doesNotExist("does not shows public key for valid github repo url");
  });

  // parity: themes.install.auto-open
  test("modal can be auto-opened with the right query params", async function (assert) {
    await visit(
      "/admin/config/customize/themes?repoUrl=testUrl&repoName=testName"
    );
    assert.dom(".admin-install-theme-modal").exists("modal is visible");
    assert.dom(".install-theme code").hasText("testUrl", "repo url is visible");

    await click(".d-modal-cancel");
    assert.strictEqual(
      currentURL(),
      "/admin/config/customize/themes",
      "query params are cleared after dismissing the modal"
    );
  });

  // parity: themes.install.popular-match
  test("installed themes are matched with the popular list by URL", async function (assert) {
    await visit("/admin/config/customize/themes");
    await click(".d-page-subheader__actions .btn-primary");

    assert
      .dom(
        '.popular-theme-item[data-name="Graceful"] .popular-theme-buttons button'
      )
      .doesNotExist("no install button is shown for installed themes");
    assert
      .dom('.popular-theme-item[data-name="Graceful"] .popular-theme-buttons')
      .hasText(i18n("admin.customize.theme.installed"));
    assert
      .dom('.popular-theme-item[data-name="Graceful"] img')
      .hasAttribute(
        "alt",
        i18n("admin.customize.theme.screenshot", { name: "Graceful" })
      );

    assert
      .dom(
        '.popular-theme-item[data-name="Mint"] .popular-theme-buttons button'
      )
      .exists("install button is shown for not installed themes");
    assert
      .dom('.popular-theme-item[data-name="Mint"] .popular-theme-screenshot')
      .doesNotHaveAttribute("href", "screenshot is not linked");
  });

  test("picks what to create, with the new select controls", async function (assert) {
    this.siteSettings.enable_new_select_controls = true;
    const select = ".install-theme-content .d-select";
    const name = ".install-theme-content__theme-name";

    await visit("/admin/config/customize/themes");
    await click(".d-page-subheader__actions .btn-primary");
    await click("#create");

    assert.dSelect(select).hasLabel(i18n("admin.customize.theme.theme"));
    assert
      .dom(dSelect(select).combobox())
      .hasAria("labelledby", /\binstall-theme-type-label\b/);
    assert
      .dom(name)
      .hasAttribute("placeholder", i18n("admin.customize.theme.theme_name"));

    await dSelect(select).select("components");

    assert
      .dom(name)
      .hasAttribute(
        "placeholder",
        i18n("admin.customize.theme.component_name")
      );
  });
});

acceptance("Admin - Themes - Install modal - Installing", function (needs) {
  needs.user({ admin: true });

  const newTheme = { id: 7, name: "Sunset", theme_fields: [], settings: [] };
  const failure = () => response(422, { errors: ["That didn't work"] });
  const failureMessage = "An error occurred: That didn't work";
  const install = ".admin-install-theme-modal .d-modal__footer .btn-primary";

  needs.pretender((server, helper) => {
    server.get("/admin/config/customize/themes", () =>
      helper.response({
        themes: [
          {
            id: 43,
            name: "Graceful",
            remote_theme: {
              remote_url: "https://github.com/discourse/graceful",
            },
          },
        ],
      })
    );
    server.get("/admin/themes", () => helper.response({ themes: [newTheme] }));
  });

  function stepImports(assert, describe) {
    pretender.post("/admin/themes/import", ({ requestBody }) => {
      assert.step(describe(requestBody));
      return response(201, { theme: newTheme });
    });
  }

  async function openModal(source) {
    await visit("/admin/config/customize/themes");
    await click(".d-page-subheader__actions .btn-primary");
    if (source) {
      await click(`.install-theme-items #${source}`);
    }
  }

  // parity: themes.install.popular.install
  test("installing a popular theme opens it", async function (assert) {
    stepImports(assert, (body) => parsePostData(body).remote);

    await openModal();
    await click('.popular-theme-item[data-name="Mint"] .btn-primary');

    assert.verifySteps(["https://github.com/discourse/discourse-mint-theme"]);
    assert.strictEqual(currentURL(), "/admin/customize/themes/7");
  });

  // parity: themes.install.upload
  test("installing a theme from a file", async function (assert) {
    stepImports(assert, (body) => body.get("theme").name);

    await openModal("local");
    assert.dom(install).isDisabled("needs a file");

    await triggerEvent("#file-input", "change", {
      files: [createFile("sunset.zip", "application/zip")],
    });
    await click(install);

    assert.verifySteps(["sunset.zip"]);
    assert.strictEqual(currentURL(), "/admin/customize/themes/7");
  });

  // parity: themes.install.duplicate
  test("a second copy of an installed theme needs another click", async function (assert) {
    stepImports(assert, (body) => parsePostData(body).remote);

    await openModal("remote");
    await fillIn(".repo input", "https://github.com/discourse/graceful.git");
    await click(install);
    assert.dom(".install-theme-warning").includesText(
      i18n("admin.customize.theme.duplicate_remote_theme", {
        name: "Graceful",
      })
    );
    assert.verifySteps([], "nothing is installed yet");

    await click(install);
    assert.verifySteps(["https://github.com/discourse/graceful.git"]);
  });

  // parity: themes.install.placeholder
  test("a private component can be set up before its key is granted access", async function (assert) {
    stepImports(assert, (body) => {
      const { component, placeholder, public_key } = parsePostData(body);
      return JSON.stringify({ component, placeholder, public_key });
    });

    await openModal("remote");
    await fillIn(".repo input", "git@example.com:sunset.git");
    const type = selectKit(
      ".install-theme-content__placeholder-type .combo-box"
    );
    await type.expand();
    await type.selectRowByValue("components");
    await click(".create-placeholder");

    assert.verifySteps([
      '{"component":"true","placeholder":"true","public_key":"publicKey"}',
    ]);
  });

  // parity: themes.install.failed
  test("a failed installation says why and keeps the modal open", async function (assert) {
    pretender.post("/admin/themes/import", failure);

    await openModal("remote");
    await fillIn(".repo input", "https://github.com/discourse/sunset");
    await click(install);

    assert.dom(".dialog-body").hasText(failureMessage);
    assert
      .dom(".repo input")
      .hasValue("https://github.com/discourse/sunset", "keeps the URL");
  });

  // parity: themes.install.create.failed
  test("a theme that can't be created says why and keeps the name", async function (assert) {
    pretender.post("/admin/themes", failure);

    await openModal("create");
    await fillIn(".install-theme-content__theme-name", "Sunset");
    await click(install);

    assert.dom(".dialog-body").hasText(failureMessage);
    assert.dom(".install-theme-content__theme-name").hasValue("Sunset");
  });

  // parity: themes.install.popular.failed
  test("says why the popular themes can't be listed", async function (assert) {
    pretender.get("/admin/config/customize/popular-themes.json", failure);

    await openModal();

    assert.dom(".dialog-body").hasText(failureMessage);
  });
});
