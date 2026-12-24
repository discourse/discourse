# frozen_string_literal: true

RSpec.describe ExtraLocalesController do
  around { |example| allow_missing_translations(&example) }

  after { ExtraLocalesController.clear_cache!(all_sites: true) }

  describe ".bundle_js_hash" do
    it "doesn't call bundle_js more than once for the same locale and bundle" do
      locale = :de
      ExtraLocalesController.expects(:bundle_js).with("admin", locale:).returns("admin_js DE").once
      expected_hash_de = Digest::SHA1.hexdigest("#{described_class::CACHE_VERSION}|admin_js DE")

      expect(ExtraLocalesController.bundle_js_hash("admin", locale:)).to eq(expected_hash_de)
      expect(ExtraLocalesController.bundle_js_hash("admin", locale:)).to eq(expected_hash_de)

      locale = :fr
      ExtraLocalesController.expects(:bundle_js).with("admin", locale:).returns("admin_js FR").once
      expected_hash_fr = Digest::SHA1.hexdigest("#{described_class::CACHE_VERSION}|admin_js FR")

      expect(ExtraLocalesController.bundle_js_hash("admin", locale:)).to eq(expected_hash_fr)
      expect(ExtraLocalesController.bundle_js_hash("admin", locale:)).to eq(expected_hash_fr)

      locale = :de
      expect(ExtraLocalesController.bundle_js_hash("admin", locale:)).to eq(expected_hash_de)

      ExtraLocalesController
        .expects(:bundle_js)
        .with("wizard", locale:)
        .returns("wizard_js DE")
        .once
      expected_hash_de = Digest::SHA1.hexdigest("#{described_class::CACHE_VERSION}|wizard_js DE")

      expect(ExtraLocalesController.bundle_js_hash("wizard", locale:)).to eq(expected_hash_de)
      expect(ExtraLocalesController.bundle_js_hash("wizard", locale:)).to eq(expected_hash_de)
    end
  end

  describe ".client_overrides_exist?" do
    after do
      I18n.reload!
      ExtraLocalesController.clear_cache!
    end

    it "returns false if there are no client-side translation overrides" do
      expect(ExtraLocalesController.client_overrides_exist?).to eq(false)

      TranslationOverride.upsert!(I18n.locale, "server.some_key", "server-side translation")
      expect(ExtraLocalesController.client_overrides_exist?).to eq(false)
    end

    it "returns true if there are client-side translation overrides" do
      expect(ExtraLocalesController.client_overrides_exist?).to eq(false)

      TranslationOverride.upsert!(I18n.locale, "js.some_key", "client-side translation")
      expect(ExtraLocalesController.client_overrides_exist?).to eq(true)
    end
  end

  describe ".bundle_js_with_hash" do
    before { described_class.stubs(:bundle_js).with("admin", locale: :en).returns("JS") }

    it "returns both JS and its hash for a given bundle" do
      expect(described_class.bundle_js_with_hash("admin", locale: :en)).to eq(
        ["JS", Digest::SHA1.hexdigest("#{described_class::CACHE_VERSION}|JS")],
      )
    end
  end

  describe ".url" do
    it "builds the locale bundle URL with a version digest" do
      expect(ExtraLocalesController.url("admin")).to match(
        %r{\A/extra-locales/\h{40}/en/admin\.js\z},
      )
    end

    it "includes subfolder path" do
      set_subfolder "/forum"
      expect(ExtraLocalesController.url("admin")).to start_with("/forum/extra-locales/")
    end

    it "includes CDN" do
      set_cdn_url "https://cdn.example.com"
      expect(ExtraLocalesController.url("admin")).to start_with(
        "https://cdn.example.com/extra-locales/",
      )
    end

    it "includes hostname param for site-specific bundles" do
      set_cdn_url "https://cdn.example.com"
      expect(ExtraLocalesController.url("admin")).to start_with(
        "https://cdn.example.com/extra-locales/",
      )
    end

    it "includes locale correctly" do
      expect(ExtraLocalesController.url("admin")).to include("/en/admin.js")
      I18n.with_locale(:fr) do
        expect(ExtraLocalesController.url("admin")).to include("/fr/admin.js")
      end
    end
  end
end
