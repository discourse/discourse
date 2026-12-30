# frozen_string_literal: true

RSpec.describe Email::Preview do
  fab!(:user)
  fab!(:component) { Fabricate(:theme, component: true) }

  describe "#initialize" do
    it "rejects invalid locales, types, themes, and missing digest timestamps" do
      [
        { email_type: "digest" },
        { email_type: "digest", since: "not-a-date" },
        { email_type: "digest", since: 1.week.ago, locale: "unsupported" },
        { email_type: "unsupported" },
        { email_type: "template:unsupported" },
        { email_type: "test_email", theme_id: 0 },
        { email_type: "test_email", theme_id: component.id },
        { email_type: "test_email", theme_id: "#{component.id}junk" },
        { email_type: "test_email", theme_id: "9999999999" },
      ].each do |args|
        expect { described_class.new(user:, **args) }.to raise_error(Discourse::InvalidParameters)
      end
    end
  end

  describe "#render" do
    it "renders localized RTL digests without creating unsubscribe links or keys" do
      SiteSetting.default_locale = "en"
      Fabricate(:topic, created_at: 1.day.ago)
      rendered = nil

      expect do
        preview = described_class.new(user:, email_type: "digest", since: 1.week.ago, locale: "ar")
        rendered = preview.render
      end.not_to change { UnsubscribeKey.count }

      arabic_label = I18n.t("user_notifications.digest.new_topics", locale: :ar)
      english_label = I18n.t("user_notifications.digest.new_topics", locale: :en)
      contents = rendered.values_at(:html_content, :text_content)
      expect(rendered[:missing_translations]).to be_nil
      expect(contents).to all(include(arabic_label))
      expect(contents).to all(exclude(english_label, "/email/unsubscribe/"))

      doc = Nokogiri::HTML5.parse(rendered[:html_content])
      expect(rendered[:html_content]).to include('xml:lang="ar"')
      expect(doc.at_css("html")["lang"]).to eq("ar")
      expect(doc.at_css("body")["dir"]).to eq("rtl")
      expect(doc.at_css("body")["style"]).to include("text-align:right")
      expect(doc.at_css(".with-dir")["dir"]).to eq("rtl")
      expect(doc.at_css(".with-dir")["style"]).to include("text-align:right")
    end

    it "renders password reset, representative, and template messages without creating credentials" do
      expected_text = {
        "password_reset" => "/u/password-reset/#{described_class::PASSWORD_RESET_TOKEN}",
        "password_reset_code" => described_class::LOGIN_CODE,
        "email_login_code" => described_class::LOGIN_CODE,
        "signup" => described_class::EMAIL_TOKEN,
        "activation_reminder" => described_class::EMAIL_TOKEN,
        "email_login" => described_class::EMAIL_TOKEN,
        "admin_login" => described_class::EMAIL_TOKEN,
        "account_created" => described_class::EMAIL_TOKEN,
        "confirm_new_email" => described_class::EMAIL_TOKEN,
        "test_email" => Discourse.base_url,
      }

      expect do
        expected_text.each do |email_type, expected|
          message = described_class.new(user:, email_type:, locale: "en").message
          expect(message.subject).to be_present
          expect((message.text_part || message).body.to_s).to include(expected)
        end

        backup =
          described_class.new(
            user:,
            email_type: "template:system_messages.backup_failed",
            locale: "en",
          ).render
        expect(backup[:subject]).to eq(I18n.t("system_messages.backup_failed.subject_template"))
        expect(backup.values_at(:html_content, :text_content)).to all(include("%{logs}"))

        pluralized =
          described_class.new(
            user:,
            email_type: "template:system_messages.reviewables_reminder",
            locale: "en",
          ).message
        expect((pluralized.text_part || pluralized).body.to_s).to include("%{mentions}", "%{count}")
      end.not_to change { EmailToken.count }
    end
  end
end
