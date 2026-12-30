# frozen_string_literal: true

RSpec.describe ::Documentation::DocsLegacyController do
  before do
    GlobalSetting.stubs(:docs_path).returns("docs")

    SiteSetting.documentation_enabled = true
    SiteSetting.documentation_homepage = "/redirect-test"
  end

  describe "#redirect_url" do
    context "when docs legacy mode is enabled" do
      before { SiteSetting.documentation_docs_legacy_enabled = true }

      context "when redirecting to a topic" do
        fab!(:topic)

        it "redirects to a visible topic" do
          get "/docs?topic=#{topic.id}"

          expect(response).to redirect_to(topic.relative_url)
          expect(response.status).to eq(302)
        end

        it "redirects /docs?topic=ID to /t/slug/id keeping extra query parameters" do
          get "/docs?topic=#{topic.id}&test=true"

          expect(response).to redirect_to("#{topic.relative_url}?test=true")
          expect(response.status).to eq(302)
        end

        it "re-encodes query parameters that would otherwise produce an invalid URL" do
          get "/docs?topic=#{topic.id}&tl=en%20t%22x&q=a%26b%3Dc"

          expect(response).to redirect_to("#{topic.relative_url}?tl=en+t%22x&q=a%26b%3Dc")
          expect(response.status).to eq(302)
        end

        it "redirects /docs.json?topic=ID to /t/slug/id.json" do
          get "/docs.json?topic=#{topic.id}&test=true"

          expect(response).to redirect_to("#{topic.relative_url}.json?test=true")
          expect(response.status).to eq(302)
        end

        it "returns 404 for a missing topic" do
          get "/docs?topic=0"

          expect(response).to have_http_status(:not_found)
        end

        it "rejects malformed topic IDs" do
          get "/docs?topic=#{topic.id}abc"
          expect(response).to have_http_status(:not_found)

          get "/docs?topic[]=#{topic.id}"
          expect(response).to have_http_status(:not_found)
        end

        it "returns 404 for a private topic the reader cannot see" do
          private_group = Fabricate(:group)
          private_category = Fabricate(:private_category, group: private_group)
          private_topic = Fabricate(:topic, category: private_category)

          get "/docs?topic=#{private_topic.id}"

          expect(response.status).to eq(404)
        end
      end

      context "when redirecting to a homepage" do
        it "redirects /docs to the page specified in the docs if one is provided" do
          get "/docs"

          expect(response).to redirect_to("/redirect-test")
          expect(response.status).to eq(302)
        end

        it "adds query parameters before the configured homepage fragment" do
          SiteSetting.documentation_homepage = "/about?section=team#staff"
          get "/docs?lang=en"

          expect(response).to redirect_to("/about?section=team&lang=en#staff")
        end

        it "redirects an empty topic to the homepage with the remaining query parameters" do
          get "/docs?topic=&lang=en"

          expect(response).to redirect_to("/redirect-test?lang=en")
        end

        it "prefixes local homepage paths with the forum subfolder" do
          set_subfolder "/forum"
          SiteSetting.documentation_homepage = "/about"

          get "/docs?lang=en"
          expect(response).to redirect_to("/forum/about?lang=en")

          SiteSetting.documentation_homepage = "/forum-guides"
          get "/knowledge-explorer"
          expect(response).to redirect_to("/forum/forum-guides")
        end

        it "keeps homepage URLs that already include the forum subfolder" do
          set_subfolder "/forum"
          SiteSetting.documentation_homepage = "/forum/about"

          get "/docs"
          expect(response).to redirect_to("/forum/about")

          SiteSetting.documentation_homepage = "/forum?lang=en"
          get "/docs"
          expect(response).to redirect_to("/forum?lang=en")
        end

        it "leaves external homepage URLs unchanged on subfolder installs" do
          set_subfolder "/forum"
          SiteSetting.documentation_homepage = "https://example.com/about"

          get "/docs"
          expect(response).to redirect_to("https://example.com/about")

          SiteSetting.documentation_homepage = "//example.com/about"
          get "/docs"
          expect(response).to redirect_to("//example.com/about")
        end

        it "re-encodes query parameters that would otherwise produce an invalid URL" do
          get "/docs?tl=d%20%7Cx"

          expect(response).to redirect_to("/redirect-test?tl=d+%7Cx")
          expect(response.status).to eq(302)
        end

        it "redirects /docs to 404 if a page is not specified in the settings" do
          SiteSetting.documentation_homepage = ""

          get "/docs"

          expect(response.status).to eq(404)
        end

        it "redirects /knowledge-explorer to the page specified in the docs if one is provided" do
          get "/knowledge-explorer"

          expect(response).to redirect_to("/redirect-test")
          expect(response.status).to eq(302)
        end
      end
    end

    context "when docs legacy mode is disabled" do
      before { SiteSetting.documentation_docs_legacy_enabled = false }

      context "when redirecting to a topic" do
        fab!(:topic)

        it "redirects /docs?topic=ID to 404" do
          get "/docs?topic=#{topic.id}"

          expect(response.status).to eq(404)
        end

        it "returns 404 for a JSON topic request" do
          get "/docs.json?topic=#{topic.id}&test=true"

          expect(response.status).to eq(404)
        end
      end

      context "when redirecting to a homepage" do
        it "redirects /docs to 404" do
          get "/docs"

          expect(response.status).to eq(404)
        end

        it "returns 404 for /knowledge-explorer" do
          get "/knowledge-explorer"

          if defined?(::Docs)
            expect(response).to redirect_to("/docs")
            follow_redirect!
          end

          expect(response.status).to eq(404)
        end
      end
    end
  end
end
