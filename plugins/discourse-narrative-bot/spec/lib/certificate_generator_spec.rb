# frozen_string_literal: true

RSpec.describe DiscourseNarrativeBot::CertificateGenerator do
  let(:user) { Fabricate(:user) }
  let(:avatar_url) { "http://test.localhost/cdn/avatar.png" }
  let(:date) { "2017-00-10" }

  describe "when an invalid date is given" do
    it "defaults to the current date" do
      expect { described_class.new(user, date, avatar_url) }.to_not raise_error
    end
  end

  describe "#logo_group" do
    describe "when SiteSetting.site_logo_small_url is blank" do
      before { SiteSetting.logo_small = "" }

      it "does not fetch an image" do
        expect(described_class.new(user, date, avatar_url).__send__(:logo_group, 1, 1, 1)).to eq(
          nil,
        )
      end
    end
  end
end
