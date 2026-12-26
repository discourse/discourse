# frozen_string_literal: true

RSpec.describe Admin::SearchLogsController do
  fab!(:admin)
  fab!(:moderator)
  fab!(:user)

  before { SearchLog.log(term: "ruby", search_type: :header, ip_address: "127.0.0.1") }

  after { SearchLog.clear_debounce_cache! }

  describe "#index" do
    shared_examples "search logs accessible" do
      # parity: logs.search-logs.access.staff
      it "returns search logs" do
        get "/admin/logs/search_logs.json"

        expect(response.status).to eq(200)

        json = response.parsed_body
        expect(json[0]["term"]).to eq("ruby")
        expect(json[0]["searches"]).to eq(1)
        expect(json[0]["ctr"]).to eq(0)
      end
    end

    context "when logged in as an admin" do
      before { sign_in(admin) }

      include_examples "search logs accessible"

      it "counts both anonymous and logged-in members' searches by default" do
        Fabricate(:search_log, term: "discobot", user: user)
        Fabricate.times(2, :search_log, term: "discobot")

        get "/admin/logs/search_logs.json"

        row = response.parsed_body.find { |entry| entry["term"] == "discobot" }
        expect(row["searches"]).to eq(3)
      end

      # parity: logs.search-logs.type-filter
      it "returns only non-staff users' searches with the non_staff_only search type" do
        Fabricate(:search_log, term: "member-search", user: user)
        Fabricate(:search_log, term: "admin-search", user: admin)
        Fabricate(:search_log, term: "moderator-search", user: moderator)
        Fabricate(:search_log, term: "anonymous-search", user: nil)

        get "/admin/logs/search_logs.json", params: { search_type: "non_staff_only" }

        expect(response.parsed_body.map { |entry| [entry["term"], entry["searches"]] }).to eq(
          [["member-search", 1]],
        )
      end

      it "returns non-staff and anonymous browser searches minus crawlers with the human_only search type" do
        SiteSetting.improved_crawler_detection = true
        Fabricate(:search_log, term: "member-search", user: user)
        Fabricate(:search_log, term: "admin-search", user: admin)
        Fabricate(:search_log, term: "anonymous-search", user: nil, session_id: "browser-session")
        Fabricate(:search_log, term: "sessionless-search", user: nil)
        Fabricate(
          :search_log,
          term: "crawler-search",
          user: nil,
          session_id: "browser-session",
          crawler: true,
        )

        get "/admin/logs/search_logs.json", params: { search_type: "human_only" }

        expect(response.parsed_body.map { |entry| [entry["term"], entry["searches"]] }).to eq(
          [["anonymous-search", 1], ["member-search", 1]],
        )
      end

      it "takes both days of a date range, and rejects ones that aren't dates" do
        %w[2026-01-04 2026-01-05 2026-01-06 2026-01-07].each do |day|
          Fabricate(:search_log, term: day, created_at: "#{day} 12:00")
        end
        range = { start_date: "2026-01-05", end_date: "2026-01-06" }

        get "/admin/logs/search_logs.json", params: range
        expect(response.parsed_body.map { it["term"] }).to contain_exactly(*range.values)

        get "/admin/logs/search_logs.json", params: { **range, end_date: "soon" }
        expect(response.status).to eq(400)
      end
    end

    context "when logged in as a moderator" do
      before { sign_in(moderator) }

      include_examples "search logs accessible"
    end

    context "when logged in as a non-staff user" do
      before { sign_in(user) }

      # parity: logs.search-logs.access.non-staff
      it "denies access with a 404 response" do
        get "/admin/logs/search_logs.json"

        expect(response.status).to eq(404)
        expect(response.parsed_body["errors"]).to include(I18n.t("not_found"))
      end
    end
  end

  describe "#term" do
    shared_examples "search log term accessible" do
      it "returns search log term" do
        get "/admin/logs/search_logs/term.json", params: { term: "ruby" }

        expect(response.status).to eq(200)

        json = response.parsed_body
        expect(json["term"]["type"]).to eq("search_log_term")
        expect(json["term"]["search_result"]).to be_present
      end
    end

    context "when logged in as an admin" do
      before { sign_in(admin) }

      include_examples "search log term accessible"

      it "returns only non-staff users' searches with the non_staff_only search type" do
        Fabricate(:search_log, term: "discobot", user: user)
        Fabricate(:search_log, term: "discobot", user: admin)
        Fabricate(:search_log, term: "discobot", user: moderator)
        Fabricate(:search_log, term: "discobot", user: nil)

        get "/admin/logs/search_logs/term.json",
            params: {
              term: "discobot",
              search_type: "non_staff_only",
            }
        expect(response.parsed_body["term"]["data"].sum { |point| point["y"] }).to eq(1)
      end
    end

    context "when logged in as a moderator" do
      before { sign_in(moderator) }

      include_examples "search log term accessible"
    end

    context "when logged in as a non-staff user" do
      before { sign_in(user) }

      it "denies access with a 404 response" do
        get "/admin/logs/search_logs/term.json", params: { term: "ruby" }

        expect(response.status).to eq(404)
        expect(response.parsed_body["errors"]).to include(I18n.t("not_found"))
      end
    end
  end
end
