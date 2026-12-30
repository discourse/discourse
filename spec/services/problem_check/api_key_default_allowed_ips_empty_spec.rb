# frozen_string_literal: true

RSpec.describe ProblemCheck::ApiKeyDefaultAllowedIpsEmpty do
  subject(:check) { described_class.new }

  describe "#call" do
    context "with the initial allow-any default" do
      before { Fabricate(:api_key) }

      it { expect(check).to be_chill_about_it }
    end

    context "when the default is empty" do
      before { SiteSetting.api_key_default_allowed_ips = "" }

      it "is chill when no active key includes the default" do
        Fabricate(:api_key, allowed_ips: %w[192.0.2.1])
        Fabricate(:api_key, revoked_at: Time.zone.now)

        expect(check).to be_chill_about_it
      end

      def expect_problem(message_key, count:)
        expect(described_class.new).to have_a_problem.with_priority("high").with_message(
          I18n.t("dashboard.problem.#{message_key}", count:, base_path: Discourse.base_path),
        )
      end

      it "counts hidden keys and distinguishes hidden-only from mixed results" do
        Fabricate(:api_key, hidden: true)
        expect_problem("api_key_default_allowed_ips_empty_hidden", count: 1)

        Fabricate(:api_key)
        expect_problem("api_key_default_allowed_ips_empty_mixed", count: 2)
      end

      it "reports active keys that include the default with links to setting and filtered view" do
        Fabricate(:api_key)
        expect_problem("api_key_default_allowed_ips_empty", count: 1)

        Fabricate(:api_key)
        expect_problem("api_key_default_allowed_ips_empty", count: 2)

        notice = AdminNotice.find_by!(identifier: "api_key_default_allowed_ips_empty")
        expect(notice.message).to include('data-setting-name="api_key_default_allowed_ips"')
        expect(notice.message).to include('data-setting-area="api_keys"')
        expect(notice.message).to include(
          %(href="#{Discourse.base_path}/admin/api/keys?uses_default=true"),
        )
      end
    end

    context "when the default has no parseable entries" do
      before do
        SiteSetting.stubs(:api_key_default_allowed_ips).returns("garbage")
        Fabricate(:api_key)
      end

      it { expect(check).to have_a_problem.with_priority("high") }
    end
  end

  describe "automatic dashboard notice refresh" do
    def current_notice
      AdminNotice.problem.find_by(identifier: "api_key_default_allowed_ips_empty")
    end

    it "creates and clears the admin notice immediately when the site setting changes" do
      Fabricate(:api_key)
      expect(current_notice).to be_nil

      SiteSetting.api_key_default_allowed_ips = ""
      expect(current_notice).to be_present
      expect(current_notice.details["count"]).to eq(1)

      SiteSetting.api_key_default_allowed_ips = "192.0.2.1"
      expect(current_notice).to be_nil
    end

    it "updates and clears the admin notice immediately on key allowlist and lifecycle changes" do
      SiteSetting.api_key_default_allowed_ips = ""
      expect(current_notice).to be_nil

      first_key = Fabricate(:api_key)
      expect(current_notice&.details&.dig("count")).to eq(1)

      second_key = Fabricate(:api_key)
      expect(current_notice&.details&.dig("count")).to eq(2)

      first_key.update!(allowed_ips: %w[192.0.2.1])
      expect(current_notice&.details&.dig("count")).to eq(1)

      second_key.update!(revoked_at: Time.zone.now)
      expect(current_notice).to be_nil

      second_key.update!(revoked_at: nil)
      expect(current_notice&.details&.dig("count")).to eq(1)

      second_key.destroy!
      expect(current_notice).to be_nil
    end
  end
end
