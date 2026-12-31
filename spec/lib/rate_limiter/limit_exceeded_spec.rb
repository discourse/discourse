# frozen_string_literal: true

RSpec.describe RateLimiter::LimitExceeded do
  describe "#description" do
    it "should return the right description" do
      [
        [3, I18n.t("rate_limiter.short_time")],
        [59, I18n.t("rate_limiter.seconds", count: 59)],
        [3599, I18n.t("rate_limiter.minutes", count: 59)],
        [7000, I18n.t("rate_limiter.hours", count: 1)],
      ].each do |available_in, time_left|
        expect(described_class.new(available_in).description).to eq(
          I18n.t("rate_limiter.too_many_requests", time_left: time_left),
        )
      end
    end

    it "returns the message for a known limiter type" do
      expect(described_class.new(60, "create_like").description).to eq(
        I18n.t(
          "rate_limiter.by_type.create_like",
          time_left: I18n.t("rate_limiter.minutes", count: 1),
        ),
      )
    end

    it "does not use a request-derived type as an I18n key" do
      cache = I18n::Base.class_variable_get(:@@normalized_key_cache)["."]
      existing_keys = cache.keys

      ["check_email_2001:db8::1", "discourse_id_revoke_#{"a." * 1_000}", "."].each do |type|
        expect(described_class.new(60, type).description).to eq(
          I18n.t(
            "rate_limiter.too_many_requests",
            time_left: I18n.t("rate_limiter.minutes", count: 1),
          ),
        )
      end

      expect((cache.keys - existing_keys).grep(/rate_limiter\.by_type\./)).to be_empty
    end

    it "returns the generic message for invalid UTF-8 and non-UTF-8 encodings" do
      invalid_utf8 = "bad\xFFtype".dup.force_encoding(Encoding::UTF_8)
      utf16 = "create-like".encode(Encoding::UTF_16LE)

      [invalid_utf8, utf16].each do |type|
        expect(described_class.new(60, type).description).to eq(
          I18n.t(
            "rate_limiter.too_many_requests",
            time_left: I18n.t("rate_limiter.minutes", count: 1),
          ),
        )
      end
    end

    context "with a site text override for the whole by_type namespace" do
      before do
        TranslationOverride.create!(
          locale: "en",
          translation_key: "rate_limiter.by_type",
          value: "Overridden namespace",
        )
        I18n.reload!
      end

      after { I18n.reload! }

      it "returns the built-in message for a known limiter type" do
        expect(described_class.new(60, "create_like").description).to eq(
          I18n.overrides_disabled do
            I18n.t(
              "rate_limiter.by_type.create_like",
              time_left: I18n.t("rate_limiter.minutes", count: 1),
            )
          end,
        )
      end

      it "returns the generic message for an unknown limiter type" do
        expect(described_class.new(60, "check_email_2001:db8::1").description).to eq(
          I18n.t(
            "rate_limiter.too_many_requests",
            time_left: I18n.t("rate_limiter.minutes", count: 1),
          ),
        )
      end

      it "keeps applying a message override for a known limiter type" do
        TranslationOverride.create!(
          locale: "en",
          translation_key: "rate_limiter.by_type.create_like",
          value: "Overridden message",
        )
        I18n.reload!

        expect(described_class.new(60, "create_like").description).to eq("Overridden message")
      end
    end
  end
end
