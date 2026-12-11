# frozen_string_literal: true

describe "I18n translation overrides" do
  describe "module-scope i18n() lookups" do
    fab!(:theme) { Fabricate(:theme, name: "Test Theme") }
    before do
      TranslationOverride.upsert!(
        SiteSetting.default_locale,
        "js.topic.create",
        "Overridden at module scope",
      )
      theme.set_field(
        target: :extra_js,
        type: :js,
        name: "discourse/connectors/below-footer/i18n-test-connector.gjs",
        value: <<~JS,
          import { i18n } from "discourse-i18n";

          const translatedString = i18n("topic.create");

          export default <template>
            <div class="i18n-test-output">{{translatedString}}</div>
          </template>
        JS
      )
      theme.save!
      SiteSetting.default_theme_id = theme.id
    end

    it "applies translation overrides to module-scope i18n() calls" do
      visit("/latest")

      expect(page).to have_css(".i18n-test-output", text: "Overridden at module scope")
    end
  end

  describe "overrides" do
    before do
      locale = SiteSetting.default_locale
      TranslationOverride.upsert!(locale, "js.dates.tiny.half_a_minute", "override for js key")
      TranslationOverride.upsert!(locale, "admin_js.admin.title", "override for admin_js key")
    end

    it "applies overrides to js and admin_js keys" do
      visit("/latest")

      js_result = page.evaluate_script("I18n.t('dates.tiny.half_a_minute')")
      expect(js_result).to eq("override for js key")

      admin_js_result = page.evaluate_script("I18n.t('admin.title')")
      expect(admin_js_result).to eq("override for admin_js key")
    end
  end

  describe "fallback locale behavior" do
    fab!(:user) { Fabricate(:user, locale: "de") }

    before do
      TranslationOverride.upsert!("de", "js.dates.tiny.half_a_minute", "de override")
      # Override in fallback locale (en) for a key that exists in both
      TranslationOverride.upsert!("en", "js.dates.tiny.x_minutes.one", "en override")
    end

    it "applies override from user locale and prefers user locale translation over fallback override" do
      sign_in(user)
      visit("/latest")

      # Override in user's locale is applied
      de_override = page.evaluate_script("I18n.t('dates.tiny.half_a_minute')")
      expect(de_override).to eq("de override")

      # User locale translation is preferred over fallback locale override
      # (de has this key, so en override should not be used)
      fallback_result = page.evaluate_script("I18n.t('dates.tiny.x_minutes', { count: 1 })")
      expect(fallback_result).not_to eq("en override")
    end
  end
end
