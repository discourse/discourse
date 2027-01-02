# frozen_string_literal: true

RSpec.describe Admin::VersionsController do
  fab!(:admin)
  fab!(:moderator)
  fab!(:user)

  before do
    Jobs::CallDiscourseHub.any_instance.stubs(:execute).returns(true)
    DiscourseUpdates.stubs(:updated_at).returns(2.hours.ago)
    DiscourseUpdates.stubs(:latest_version).returns("1.2.33")
  end

  describe "#show" do
    shared_examples "version info accessible" do
      # parity: updates.version-check.latest
      # parity: updates.version-check.access.moderator
      it "returns the currently available version" do
        get "/admin/version_check.json"
        expect(response.status).to eq(200)
        json = response.parsed_body
        expect(json["latest_version"]).to eq("1.2.33")
      end

      # parity: updates.version-check.installed
      it "returns the installed version" do
        get "/admin/version_check.json"
        json = response.parsed_body
        expect(response.status).to eq(200)
        expect(json["installed_version"]).to eq(Discourse::VERSION::STRING)
      end

      it "says when Discourse was last updated" do
        Discourse.stubs(:last_commit_date).returns(Time.zone.parse("2026-12-01T10:00:00Z"))

        get "/admin/version_check.json"
        expect(Time.zone.parse(response.parsed_body["discourse_updated_at"])).to eq_time(
          Time.zone.parse("2026-12-01T10:00:00Z"),
        )
      end
    end

    context "when logged in as admin" do
      before { sign_in(admin) }

      include_examples "version info accessible"
    end

    context "when logged in as a moderator" do
      before { sign_in(moderator) }

      include_examples "version info accessible"
    end

    context "when logged in as a non-staff user" do
      before { sign_in(user) }

      # parity: updates.version-check.access.non-staff
      it "denies access with a 404 response" do
        get "/admin/version_check.json"

        expect(response.status).to eq(404)
        expect(response.parsed_body["errors"]).to include(I18n.t("not_found"))
        expect(response.parsed_body["latest_version"]).to be_nil
        expect(response.parsed_body["installed_version"]).to be_nil
      end
    end
  end
end
