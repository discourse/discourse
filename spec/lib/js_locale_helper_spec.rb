# frozen_string_literal: true

RSpec.describe JsLocaleHelper do
  let(:v8_ctx) do
    ctx = MiniRacer::Context.new
    ctx.eval("var window = globalThis;")
    ctx
  end

  before { JsLocaleHelper.clear_cache! }
  after { JsLocaleHelper.clear_cache! }

  describe "#output_locale" do
    it "doesn't change the cached translations hash" do
      I18n.locale = :fr
      expect(JsLocaleHelper.output_locale("fr").length).to be > 0
      expect(JsLocaleHelper.translations_for("fr")["fr"].keys).to contain_exactly(
        "js",
        "admin_js",
        "wizard_js",
      )
    end

    shared_examples "formatting dates with ASCII digits" do |locale:, moment_locale:|
      it "configures the expected Moment locale and ASCII date digits" do
        v8_ctx.eval(File.read(VendoredAssets.path("moment/moment.js")))
        v8_ctx.eval("moment.tz = {};")
        v8_ctx.eval(JsLocaleHelper.output_locale(locale))
        v8_ctx.eval("window._discourse_locale_data.configureMoment();")

        expect(v8_ctx.eval("moment.locale()")).to eq(moment_locale)
        expect(v8_ctx.eval('moment("2026-05-01").format("YYYY-MM-DD")')).to eq("2026-05-01")
      end
    end

    context "with the ar locale" do
      include_examples "formatting dates with ASCII digits", locale: "ar", moment_locale: "ar"
    end

    context "with the fa_IR locale" do
      include_examples "formatting dates with ASCII digits", locale: "fa_IR", moment_locale: "fa"
    end

    it "caches static JS across repeated calls and invalidates on clear_cache!" do
      JsLocaleHelper
        .expects(:translations_for)
        .with("en")
        .returns({ "en" => { "js" => { "k" => "v1" } } }, { "en" => { "js" => { "k" => "v2" } } })
        .twice

      first = JsLocaleHelper.output_locale("en")
      second = JsLocaleHelper.output_locale("en")
      expect(second).to eq(first)
      expect(first).to include('"k":"v1"')

      JsLocaleHelper.clear_cache!

      third = JsLocaleHelper.output_locale("en")
      expect(third).to include('"k":"v2"')
    end

    it "invalidates cached static JS on set_translations" do
      JsLocaleHelper.set_translations("en", "en" => { "js" => { "greeting" => "hello" } })
      expect(JsLocaleHelper.output_locale("en")).to include('"greeting":"hello"')

      JsLocaleHelper.set_translations("en", "en" => { "js" => { "greeting" => "hi" } })
      expect(JsLocaleHelper.output_locale("en")).to include('"greeting":"hi"')
    end

    context "with date format translation overrides" do
      after { I18n.reload! }

      it "reflects dates.short_date overrides without clearing the cache" do
        custom_format = "YYYY/MM/DD"
        I18n.locale = :en

        initial = JsLocaleHelper.output_locale("en")
        expect(initial).not_to include(custom_format)

        TranslationOverride.upsert!(:en, "dates.short_date", custom_format)

        updated = JsLocaleHelper.output_locale("en")
        expect(updated).to include(
          "moment.fn.shortDate = function(){ return this.format('#{custom_format}'); };",
        )
      end
    end

    it "bypasses the static JS cache in development" do
      Rails.env.stubs(:development?).returns(true)
      JsLocaleHelper
        .expects(:translations_for)
        .with("en")
        .returns({ "en" => { "js" => { "k" => "v1" } } }, { "en" => { "js" => { "k" => "v2" } } })
        .twice

      expect(JsLocaleHelper.output_locale("en")).to include('"k":"v1"')
      expect(JsLocaleHelper.output_locale("en")).to include('"k":"v2"')
    end
  end

  describe ".output_extra_locales" do
    it "caches static JS across repeated calls and invalidates on clear_cache!" do
      JsLocaleHelper
        .expects(:translations_for)
        .with("en")
        .returns(
          { "en" => { "admin_js" => { "k" => "v1" } } },
          { "en" => { "admin_js" => { "k" => "v2" } } },
        )
        .twice

      first = JsLocaleHelper.output_extra_locales("admin_js", "en")
      second = JsLocaleHelper.output_extra_locales("admin_js", "en")
      expect(second).to equal(first)
      expect(first).to include('"k":"v1"')

      JsLocaleHelper.clear_cache!

      third = JsLocaleHelper.output_extra_locales("admin_js", "en")
      expect(third).to include('"k":"v2"')
    end

    it "invalidates cached static JS on set_translations" do
      JsLocaleHelper.set_translations("en", "en" => { "admin_js" => { "title" => "old" } })
      expect(JsLocaleHelper.output_extra_locales("admin_js", "en")).to include('"title":"old"')

      JsLocaleHelper.set_translations("en", "en" => { "admin_js" => { "title" => "new" } })
      expect(JsLocaleHelper.output_extra_locales("admin_js", "en")).to include('"title":"new"')
    end

    it "bypasses the static JS cache in development" do
      Rails.env.stubs(:development?).returns(true)
      JsLocaleHelper
        .expects(:translations_for)
        .with("en")
        .returns(
          { "en" => { "admin_js" => { "k" => "v1" } } },
          { "en" => { "admin_js" => { "k" => "v2" } } },
        )
        .twice

      expect(JsLocaleHelper.output_extra_locales("admin_js", "en")).to include('"k":"v1"')
      expect(JsLocaleHelper.output_extra_locales("admin_js", "en")).to include('"k":"v2"')
    end
  end

  # rubocop:disable Discourse/NoIterationOverRSpecDefinitions
  LocaleSiteSetting.values.each do |locale|
    it "generates valid JS for #{locale[:value]} locale" do
      js = JsLocaleHelper.output_locale(locale[:value])
      v8_ctx.eval(js)
    end

    it "finds moment.js locale file for #{locale[:value]}" do
      content = JsLocaleHelper.moment_locale(locale[:value])

      if (locale[:value] == SiteSettings::DefaultsProvider::DEFAULT_LOCALE)
        expect(content).to eq("")
      else
        expect(content).to_not eq("")
      end
    end

    it "generates valid MF locales for the '#{locale[:value]}' locale" do
      expect(described_class.output_MF(locale[:value])).not_to match(/Failed to compile/)
    end
  end
  # rubocop:enable Discourse/NoIterationOverRSpecDefinitions

  describe ".output_client_overrides" do
    subject(:client_overrides) { described_class.output_client_overrides("en") }

    before do
      Fabricate(
        :translation_override,
        locale: "en",
        translation_key: "js.user.preferences.title",
        value: "SHOULD_SHOW",
      )
      Fabricate(
        :translation_override,
        locale: "en",
        translation_key: "js.user.preferences",
        value: "SHOULD_NOT_SHOW",
        status: "deprecated",
      )
    end

    it "does not output deprecated translation overrides" do
      expect(client_overrides).to include("SHOULD_SHOW")
      expect(client_overrides).not_to include("SHOULD_NOT_SHOW")
    end
  end
end
