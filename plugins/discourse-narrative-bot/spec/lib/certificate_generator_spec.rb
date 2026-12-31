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

  describe "#new_user_track" do
    describe "when SiteSetting.site_logo_small_url is blank" do
      before { SiteSetting.logo_small = "" }

      it "renders only the avatar image" do
        svg = described_class.new(user, date, avatar_url).new_user_track
        expect(Nokogiri.XML(svg).css("image").map { |image| image["href"] }).to eq([avatar_url])
      end
    end
  end
end
