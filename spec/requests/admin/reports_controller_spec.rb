# frozen_string_literal: true

RSpec.describe Admin::ReportsController do
  fab!(:admin)
  fab!(:moderator)
  fab!(:user)

  describe "#index" do
    context "when logged in as an admin" do
      before { sign_in(admin) }

      # parity: reports.access.admin-only-reports
      it "includes admin-only reports" do
        get "/admin/reports.json"
        expect(response.parsed_body["reports"].map { |r| r["type"] }).to include(
          *Report::ADMIN_ONLY_REPORTS,
        )
      end

      it "leaves out the dashboard state with the new admin navigation off" do
        SiteSetting.admin_new_navigation = false

        get "/admin/reports.json"

        expect(response.parsed_body["reports"].first).not_to have_key("dashboard_mounted")
        expect(response.parsed_body["reports"].first).not_to have_key("dashboard_mountable")
      end

      context "with the new admin navigation on" do
        before { SiteSetting.admin_new_navigation = true }

        it "says which reports are on the dashboard and which can be" do
          AdminDashboardReport.create!(source: "core_report", identifier: "signups")
          Report.dashboard_excluded_report_types << "topics"

          get "/admin/reports.json"

          reports = response.parsed_body["reports"].index_by { |r| r["type"] }
          expect(reports["signups"]).to include(
            "dashboard_mounted" => true,
            "dashboard_mountable" => true,
          )
          expect(reports["posts"]).to include(
            "dashboard_mounted" => false,
            "dashboard_mountable" => true,
          )
          expect(reports["topics"]).to include("dashboard_mountable" => false)
        ensure
          Report.dashboard_excluded_report_types.delete("topics")
        end
      end
    end

    context "when logged in as a moderator" do
      before { sign_in(moderator) }

      it "leaves out the dashboard state with the new admin navigation on" do
        SiteSetting.admin_new_navigation = true

        get "/admin/reports.json"

        expect(response.parsed_body["reports"].first).not_to have_key("dashboard_mounted")
      end

      # parity: reports.access.admin-only-reports
      it "excludes admin-only reports" do
        get "/admin/reports.json"
        expect(response.parsed_body["reports"].map { |r| r["type"] }).not_to include(
          *Report::ADMIN_ONLY_REPORTS,
        )
      end
    end

    before { sign_in(admin) }

    it "excludes page view mobile reports" do
      get "/admin/reports.json"
      expect(response.parsed_body["reports"].map { |r| r["type"] }).not_to include(
        "page_view_anon_browser_mobile_reqs",
        "page_view_logged_in_browser_mobile_reqs",
        "page_view_anon_mobile_reqs",
        "page_view_logged_in_mobile_reqs",
      )
    end

    it "excludes about and storage stats reports" do
      get "/admin/reports.json"
      expect(response.parsed_body["reports"].map { |r| r["type"] }).not_to include(
        "report_about",
        "report_storage_stats",
      )
    end

    context "when use_legacy_pageviews is true" do
      before { SiteSetting.use_legacy_pageviews = true }

      it "excludes the site_traffic report and includes legacy pageview reports" do
        get "/admin/reports.json"
        expect(response.parsed_body["reports"].map { |r| r[:type] }).not_to include("site_traffic")
        expect(response.parsed_body["reports"].map { |r| r[:type] }).to include(
          *Report::HIDDEN_LEGACY_PAGEVIEW_REPORTS,
        )
      end
    end

    context "when use_legacy_pageviews is false" do
      before { SiteSetting.use_legacy_pageviews = false }

      it "includes the site_traffic report and excludes legacy pageview reports" do
        get "/admin/reports.json"
        expect(response.parsed_body["reports"].map { |r| r[:type] }).to include("site_traffic")
        expect(response.parsed_body["reports"].map { |r| r[:type] }).not_to include(
          *Report::HIDDEN_LEGACY_PAGEVIEW_REPORTS,
        )
      end
    end
  end

  describe "#bulk" do
    context "when logged in as an admin" do
      before { sign_in(admin) }

      context "with valid params" do
        fab!(:topic)

        it "renders the reports as JSON" do
          get "/admin/reports/bulk.json",
              params: {
                reports: {
                  topics: {
                    limit: 10,
                  },
                  likes: {
                    limit: 10,
                  },
                },
              }

          expect(response.status).to eq(200)
          expect(response.parsed_body["reports"].count).to eq(2)
        end

        # parity: reports.bulk.cached
        it "answers from the cache only when asked to" do
          count = ->(cache) do
            get "/admin/reports/bulk.json",
                params: {
                  reports: {
                    topics: {
                      cache:,
                      facets: %w[total],
                    },
                  },
                }
            response.parsed_body["reports"].first["total"]
          end
          first = count.(true)
          Fabricate(:topic)

          expect(count.(true)).to eq(first)
          expect(count.(nil)).to eq(first + 1)
        end

        it "uses the user's locale for report names and descriptions" do
          SiteSetting.allowed_user_locales = "all"
          admin.update!(locale: "es")
          get "/admin/reports/bulk.json",
              params: {
                reports: {
                  topics: {
                    limit: 10,
                  },
                  likes: {
                    limit: 10,
                  },
                },
              }

          expect(response.status).to eq(200)
          expect(response.parsed_body["reports"].first["title"]).to eq(
            I18n.t("reports.topics.title", locale: "es"),
          )
          expect(response.parsed_body["reports"].first["description"]).to eq(
            I18n.t("reports.topics.description", locale: "es"),
          )
        end
      end

      context "with invalid params" do
        context "with invalid report_type format" do
          it "returns 404 when report_type contains special characters" do
            get "/admin/reports/bulk.json", params: { reports: { "!!&asdfasdf" => { limit: 10 } } }

            expect(response.status).to eq(404)
          end

          it "returns 404 when report_type contains path traversal characters" do
            get "/admin/reports/bulk.json", params: { reports: { "../../etc" => { limit: 10 } } }

            expect(response.status).to eq(404)
          end
        end

        context "when limit param is invalid" do
          include_examples "invalid limit params",
                           "/admin/reports/topics.json",
                           described_class::REPORTS_LIMIT
        end

        context "with nonexistent report" do
          it "returns not found reports" do
            get "/admin/reports/bulk.json",
                params: {
                  reports: {
                    topics: {
                      limit: 10,
                    },
                    not_found: {
                      limit: 10,
                    },
                  },
                }

            expect(response.status).to eq(200)
            expect(response.parsed_body["reports"].count).to eq(2)
            expect(response.parsed_body["reports"][0]["type"]).to eq("topics")
            expect(response.parsed_body["reports"][1]["type"]).to eq("not_found")
          end
        end

        context "with invalid start or end dates" do
          it "doesn't return 500 error" do
            get "/admin/reports/bulk.json",
                params: {
                  reports: {
                    topics: {
                      limit: 10,
                      start_date: "2015-0-1",
                    },
                  },
                }
            expect(response.status).to eq(400)

            get "/admin/reports/bulk.json",
                params: {
                  reports: {
                    topics: {
                      limit: 10,
                      end_date: "2015-0-1",
                    },
                  },
                }
            expect(response.status).to eq(400)
          end
        end
      end
    end

    context "when logged in as a moderator" do
      before { sign_in(moderator) }

      it "returns report" do
        Fabricate(:topic)

        get "/admin/reports/bulk.json",
            params: {
              reports: {
                topics: {
                  limit: 10,
                },
                likes: {
                  limit: 10,
                },
              },
            }

        expect(response.status).to eq(200)
        expect(response.parsed_body["reports"].count).to eq(2)
      end

      # parity: reports.access.admin-only-reports
      it "marks admin-only reports as not_found" do
        get "/admin/reports/bulk.json",
            params: {
              reports: {
                topics: {
                  limit: 10,
                },
                admin_logins: {
                  limit: 10,
                },
                top_uploads: {
                  limit: 10,
                },
                topic_view_stats: {
                  limit: 10,
                },
              },
            }

        expect(response.status).to eq(200)
        expect(response.parsed_body["reports"].count).to eq(4)
        expect(response.parsed_body["reports"][0]["type"]).to eq("topics")
        expect(response.parsed_body["reports"][1]).to include("error" => "not_found", "data" => nil)
        expect(response.parsed_body["reports"][2]).to include("error" => "not_found", "data" => nil)
        expect(response.parsed_body["reports"][3]).to include("error" => "not_found", "data" => nil)
      end

      # parity: reports.show.moderator-aggregates-only
      it "returns aggregates but not related items for identity-level reports" do
        get "/admin/reports/bulk.json",
            params: {
              reports: {
                signups: {
                  include_related_items: false,
                },
                new_contributors: {
                  include_related_items: true,
                },
              },
            }

        expect(response.status).to eq(200)
        expect(response.parsed_body["reports"][0]["type"]).to eq("signups")
        expect(response.parsed_body["reports"][1]["type"]).to eq("new_contributors")
        expect(
          response.parsed_body["reports"].filter_map { |report| report["related_items"] },
        ).to be_empty
      end

      it "redacts suspicious login IP addresses when IP viewing is disabled" do
        SiteSetting.moderators_view_ips = false
        DiscourseIpInfo.stubs(:get).returns(location: "Earth")
        user.user_auth_token_logs.create!(
          action: "suspicious",
          client_ip: "1.1.1.1",
          user_agent: "Mozilla/5.0",
          created_at: 1.hour.ago,
        )

        get "/admin/reports/bulk.json", params: { reports: { suspicious_logins: { limit: 10 } } }

        expect(response.status).to eq(200)
        expect(response.parsed_body["reports"].count).to eq(1)

        report = response.parsed_body["reports"].first
        row = report["data"].first
        expect(report["type"]).to eq("suspicious_logins")
        expect(row["username"]).to eq(user.username)
        expect(row["client_ip"]).to be_nil
        expect(row["location"]).to eq("Earth")
      end
    end

    context "when logged in as a non-staff user" do
      before { sign_in(user) }

      # parity: reports.access.non-staff-404
      it "denies access with a 404 response" do
        get "/admin/reports/bulk.json",
            params: {
              reports: {
                topics: {
                  limit: 10,
                },
                not_found: {
                  limit: 10,
                },
              },
            }

        expect(response.status).to eq(404)
        expect(response.parsed_body["errors"]).to include(I18n.t("not_found"))
      end
    end

    context "when use_legacy_pageviews is true" do
      before do
        SiteSetting.use_legacy_pageviews = true
        sign_in(admin)
      end

      it "marks the site_traffic report as not_found and does not run it" do
        get "/admin/reports/bulk.json",
            params: {
              reports: {
                site_traffic: {
                  limit: 10,
                },
                consolidated_page_views: {
                  limit: 10,
                },
                consolidated_page_views_browser_detection: {
                  limit: 10,
                },
                page_view_anon_reqs: {
                  limit: 10,
                },
                page_view_logged_in_reqs: {
                  limit: 10,
                },
              },
            }

        expect(response.status).to eq(200)
        expect(response.parsed_body["reports"].count).to eq(5)
        expect(response.parsed_body["reports"][0]).to include("error" => "not_found", "data" => nil)
        expect(response.parsed_body["reports"][1]["type"]).to eq("consolidated_page_views")
        expect(response.parsed_body["reports"][2]["type"]).to eq(
          "consolidated_page_views_browser_detection",
        )
        expect(response.parsed_body["reports"][3]["type"]).to eq("page_view_anon_reqs")
        expect(response.parsed_body["reports"][4]["type"]).to eq("page_view_logged_in_reqs")
      end
    end

    context "when use_legacy_pageviews is false" do
      before do
        SiteSetting.use_legacy_pageviews = false
        sign_in(admin)
      end

      it "marks the legacy pageview reports as not_found and does not run them" do
        get "/admin/reports/bulk.json",
            params: {
              reports: {
                site_traffic: {
                  limit: 10,
                },
                consolidated_page_views: {
                  limit: 10,
                },
                consolidated_page_views_browser_detection: {
                  limit: 10,
                },
                page_view_anon_reqs: {
                  limit: 10,
                },
                page_view_logged_in_reqs: {
                  limit: 10,
                },
              },
            }

        expect(response.status).to eq(200)
        expect(response.parsed_body["reports"].count).to eq(5)
        expect(response.parsed_body["reports"][0]["type"]).to eq("site_traffic")
        expect(response.parsed_body["reports"][1]["type"]).to eq("consolidated_page_views")
        expect(response.parsed_body["reports"][2]).to include("error" => "not_found", "data" => nil)
        expect(response.parsed_body["reports"][3]).to include("error" => "not_found", "data" => nil)
        expect(response.parsed_body["reports"][4]).to include("error" => "not_found", "data" => nil)
      end
    end
  end

  describe "#show" do
    context "when logged in as an admin" do
      before { sign_in(admin) }

      context "with invalid id form" do
        let(:invalid_id) { "!!&asdfasdf" }

        it "returns 404" do
          get "/admin/reports/#{invalid_id}.json"
          expect(response.status).to eq(404)
        end
      end

      context "with valid type form" do
        context "with missing report" do
          it "returns a 404 error" do
            get "/admin/reports/nonexistent.json"
            expect(response.status).to eq(404)
          end
        end

        context "when a report is found" do
          it "renders the report as JSON" do
            Fabricate(:topic)
            get "/admin/reports/topics.json"

            expect(response.status).to eq(200)
            expect(response.parsed_body["report"]["total"]).to eq(1)
          end

          it "only includes related items when requested" do
            Fabricate(:user, created_at: 1.hour.ago)

            get "/admin/reports/signups.json", params: { cache: true }
            expect(response.parsed_body["report"]).not_to have_key("related_items")

            get "/admin/reports/signups.json", params: { cache: true, include_related_items: true }
            expect(response.parsed_body["report"]["related_items"]["users"]).to be_present

            get "/admin/reports/signups.json", params: { cache: true }
            expect(response.parsed_body["report"]).not_to have_key("related_items")
          end
        end

        context "when limit param is invalid" do
          include_examples "invalid limit params",
                           "/admin/reports/topics.json",
                           described_class::REPORTS_LIMIT
        end
      end

      describe "when report is scoped to a category" do
        fab!(:category)
        fab!(:topic) { Fabricate(:topic, category: category) }
        fab!(:other_topic, :topic)

        it "renders the report as JSON" do
          get "/admin/reports/topics.json", params: { category_id: category.id }

          expect(response.status).to eq(200)

          report = response.parsed_body["report"]

          expect(report["type"]).to eq("topics")
          expect(report["data"].count).to eq(1)
        end
      end

      describe "when report is scoped to a group" do
        fab!(:user)
        fab!(:other_user, :user)
        fab!(:group)

        it "renders the report as JSON" do
          group.add(user)

          get "/admin/reports/signups.json", params: { group_id: group.id }

          expect(response.status).to eq(200)

          report = response.parsed_body["report"]

          expect(report["type"]).to eq("signups")
          expect(report["data"].count).to eq(1)
        end
      end

      describe "posters_by_member_type_members (internal drill-down report)" do
        it "is excluded from the reports catalog but still fetchable directly" do
          get "/admin/reports.json"
          expect(response.parsed_body["reports"].map { |r| r["type"] }).not_to include(
            "posters_by_member_type_members",
          )

          get "/admin/reports/posters_by_member_type_members.json",
              params: {
                filters: {
                  group: "staff",
                },
              }

          expect(response.status).to eq(200)
          expect(response.parsed_body["report"]["type"]).to eq("posters_by_member_type_members")
        end

        it "returns a not_found error for an unparseable group token" do
          get "/admin/reports/posters_by_member_type_members.json",
              params: {
                filters: {
                  group: "not-a-real-token",
                },
              }

          expect(response.status).to eq(200)
          expect(response.parsed_body["report"]["error"]).to eq("not_found")
        end
      end
    end

    context "when logged in as a moderator" do
      before { sign_in(moderator) }

      it "returns report" do
        Fabricate(:topic)

        get "/admin/reports/topics.json"

        expect(response.status).to eq(200)
        expect(response.parsed_body["report"]["total"]).to eq(1)
      end

      it "returns report aggregates without identity-level data" do
        get "/admin/reports/signups.json"

        expect(response.status).to eq(200)
        expect(response.parsed_body["report"]["type"]).to eq("signups")

        get "/admin/reports/signups.json", params: { include_related_items: true }

        expect(response.status).to eq(200)
        expect(response.parsed_body["report"]).not_to have_key("related_items")
      end

      context "when moderators cannot view IPs" do
        before do
          SiteSetting.moderators_view_ips = false
          DiscourseIpInfo.stubs(:get).returns(location: "Earth")

          user.user_auth_token_logs.create!(
            action: "suspicious",
            client_ip: "1.1.1.1",
            user_agent: "Mozilla/5.0",
            created_at: 1.hour.ago,
          )
        end

        it "redacts suspicious login IP address while retaining location" do
          get "/admin/reports/suspicious_logins.json"

          expect(response.status).to eq(200)

          row = response.parsed_body.dig("report", "data", 0)
          expect(row["username"]).to eq(user.username)
          expect(row["client_ip"]).to be_nil
          expect(row["location"]).to eq("Earth")
        end
      end

      it "does not allow accessing admin-only reports" do
        Report::ADMIN_ONLY_REPORTS.each do |report_type|
          get "/admin/reports/#{report_type}.json"

          expect(response.status).to eq(404)
          expect(response.parsed_body["errors"]).to include(I18n.t("not_found"))
        end
      end
    end

    context "when logged in as a non-staff user" do
      before { sign_in(user) }

      it "denies access with a 404 response" do
        get "/admin/reports/topics.json"

        expect(response.status).to eq(404)
        expect(response.parsed_body["errors"]).to include(I18n.t("not_found"))
      end
    end

    context "when use_legacy_pageviews is true" do
      before do
        SiteSetting.use_legacy_pageviews = true
        sign_in(admin)
      end

      it "does not allow running site_traffic report" do
        Report::HIDDEN_PAGEVIEW_REPORTS.each do |report_type|
          get "/admin/reports/#{report_type}.json"
          expect(response.status).to eq(404)
          expect(response.parsed_body["errors"]).to include(I18n.t("not_found"))
        end
      end

      it "does not allow running the page_view_legacy_total_reqs report" do
        get "/admin/reports/page_view_legacy_total_reqs.json"
        expect(response.status).to eq(404)
      end
    end

    context "when use_legacy_pageviews is false" do
      before do
        SiteSetting.use_legacy_pageviews = false
        sign_in(admin)
      end

      it "does not allow running legacy pageview reports" do
        Report::HIDDEN_LEGACY_PAGEVIEW_REPORTS.each do |report_type|
          get "/admin/reports/#{report_type}.json"
          expect(response.status).to eq(404)
          expect(response.parsed_body["errors"]).to include(I18n.t("not_found"))
        end
      end

      it "does allow running the page_view_legacy_total_reqs report" do
        get "/admin/reports/page_view_legacy_total_reqs.json"
        expect(response.status).to eq(200)
      end
    end

    context "with browser pageview reports" do
      let(:browser_pageview_reports) do
        %w[top_countries_by_browser_pageviews top_entry_urls top_referrers_by_browser_pageviews]
      end

      it "lets an admin run them" do
        sign_in(admin)
        SiteSetting.use_legacy_pageviews = false

        browser_pageview_reports.each do |report_type|
          get "/admin/reports/#{report_type}.json"
          expect(response.status).to eq(200)
        end
      end

      it "denies a moderator" do
        sign_in(moderator)

        browser_pageview_reports.each do |report_type|
          get "/admin/reports/#{report_type}.json"
          expect(response.status).to eq(404)
        end
      end
    end
  end
end
