import { render } from "@ember/test-helpers";
import { module, test } from "qunit";
import PostTranslations from "discourse/components/modal/post-translations";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import dSelect from "discourse/tests/helpers/d-select-helper";
import { i18n } from "discourse-i18n";

module("Integration | Component | Modal | post-translations", function (hooks) {
  setupRenderingTest(hooks);

  test("with the new select controls, names languages in both languages and by code", async function (assert) {
    this.siteSettings.enable_new_select_controls = true;
    this.siteSettings.available_locales = [
      {
        value: "fr",
        name: "French (Français)",
        localized_name: "French",
        native_name: "Français",
      },
    ];
    pretender.get("/post_localizations/9", () =>
      response({ post_localizations: [] })
    );
    const model = {
      post: { id: 9, locale: "tlh", can_localize_post: true },
    };

    await render(
      <template>
        <PostTranslations @inline={{true}} @model={{model}} />
      </template>
    );

    const field = ".post-translations-modal__post-language .d-select";
    assert
      .dSelect(field)
      .hasLabel("tlh (tlh)", "a language the site doesn't know");

    await dSelect(field).clear();
    assert
      .dom(`${field} [role='combobox']`)
      .hasAttribute(
        "placeholder",
        i18n("post.localizations.post_language_selector.none")
      );

    await dSelect(field).open();
    assert
      .dom("[role='option'][data-value='fr']")
      .includesText("French (fr)")
      .includesText("Français");
    assert
      .dom("[role='option'][data-value='fr'] [lang='fr']")
      .hasText("Français");
  });
});
