# frozen_string_literal: true

RSpec.describe ProblemCheck::ApiKeyDefaultAllowedIpsEmpty do
  subject(:check) { described_class.new }

  describe ".call" do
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

      it "reports active keys that include the default" do
        Fabricate(:api_key)
        Fabricate(:api_key)

        expect(check).to have_a_problem.with_priority("high").with_message(
          I18n.t(
            "dashboard.problem.api_key_default_allowed_ips_empty",
            count: 2,
            base_path: Discourse.base_path,
          ),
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
end
