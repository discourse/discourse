#frozen_string_literal: true

RSpec.describe DiscourseAi::Agents::Tools::Google do
  fab!(:llm_model)
  let(:bot_user) { DiscourseAi::AiBot::EntryPoint.find_user_from_model(llm_model.name) }
  let(:llm) { DiscourseAi::Completions::Llm.proxy(llm_model) }
  let(:progress_blk) { Proc.new {} }
  let(:search) { described_class.new({ query: "some search term" }, bot_user: bot_user, llm: llm) }

  before do
    enable_current_plugin
    SiteSetting.ai_bot_enabled = true
    SiteSetting.ai_google_custom_search_api_key = "abc"
    SiteSetting.ai_google_custom_search_cx = "cx"
  end

  describe "#process" do
<<<<<<< refs/backport/target
    it "will not explode if there are no results" do
=======
    it "sends the API key in a header to the configured endpoint" do
      SiteSetting.ai_google_custom_search_url = "https://search.example.com/customsearch/v1"
>>>>>>> refs/backport/source
      json_text = { searchInformation: { totalResults: "0" } }.to_json

      stub_request(
        :get,
<<<<<<< refs/backport/target
        "https://www.googleapis.com/customsearch/v1?cx=cx&key=abc&num=10&q=some%20search%20term",
      ).to_return(status: 200, body: json_text, headers: {})
=======
        "https://search.example.com/customsearch/v1?cx=cx&num=10&q=some%20search%20term",
      ).with(headers: { "X-Goog-Api-Key" => "abc" }).to_return(
        status: 200,
        body: json_text,
        headers: {
        },
      )
>>>>>>> refs/backport/source

      info = search.invoke(&progress_blk).to_json

      expect(search.results_count).to eq(0)
      expect(info).to_not include("oops")
    end

    it "returns the generic error when the request URL is too long" do
      search =
        described_class.new(
          { query: "a" * UrlHelper::MAX_URL_LENGTH },
          bot_user: bot_user,
          llm: llm,
        )

      expect(search.invoke(&progress_blk)).to eq(described_class::ERROR_MESSAGE)
    end

    it "returns the generic error when the response is not JSON" do
      stub_request(:get, %r{\Ahttps://www\.googleapis\.com/customsearch/v1}).to_return(
        status: 502,
        body: "<html>Bad gateway</html>",
      )

      expect(search.invoke(&progress_blk)).to eq(described_class::ERROR_MESSAGE)
    end

    it "returns the generic error when the response is malformed" do
      stub_request(:get, %r{\Ahttps://www\.googleapis\.com/customsearch/v1}).to_raise(
        Net::HTTPBadResponse.new("wrong status line"),
      )

      messages =
        track_log_messages do
          expect(search.invoke(&progress_blk)).to eq(described_class::ERROR_MESSAGE)
        end

      expect(messages.warnings).to contain_exactly(
        "Google Custom Search failed: Net::HTTPBadResponse",
      )
    end

    it "logs only the code of an error response" do
      stub_request(:get, %r{\Ahttps://www\.googleapis\.com/customsearch/v1}).to_return(
        { body: { error: { code: 403, message: "Permission denied" } }.to_json },
        { body: { error: { code: 429, message: "Quota exceeded" } }.to_json },
      )

      messages = track_log_messages { 2.times { search.invoke(&progress_blk) } }

      expect(messages.warnings).to contain_exactly(
        "Google Custom Search returned an error: 403",
        "Google Custom Search is Rate Limited: 429",
      )
    end

    it "supports base_query" do
      base_query = "site:discourse.org"

      search =
        described_class.new(
          { query: "some search term" },
          bot_user: bot_user,
          llm: llm,
          agent_options: {
            "base_query" => base_query,
          },
        )

      json_text = { searchInformation: { totalResults: "0" } }.to_json

<<<<<<< refs/backport/target
      stub_request(
        :get,
        "https://www.googleapis.com/customsearch/v1?cx=cx&key=abc&num=10&q=site:discourse.org%20some%20search%20term",
      ).to_return(status: 200, body: json_text, headers: {})
=======
      stub =
        stub_request(
          :get,
          "https://www.googleapis.com/customsearch/v1?cx=cx&num=10&q=site:discourse.org%20some%20search%20term",
        ).to_return(status: 200, body: json_text, headers: {})
>>>>>>> refs/backport/source

      search.invoke(&progress_blk)
    end

    it "can generate correct info" do
      json_text = {
        searchInformation: {
          totalResults: "2",
        },
        items: [
          {
            title: "title1",
            link: "link1",
            snippet: "snippet1",
            displayLink: "displayLink1",
            formattedUrl: "formattedUrl1",
            oops: "do no include me ... oops",
          },
          {
            title: "title2",
            link: "link2",
            displayLink: "displayLink1",
            formattedUrl: "formattedUrl1",
            oops: "do no include me ... oops",
          },
        ],
      }.to_json

      stub_request(
        :get,
        "https://www.googleapis.com/customsearch/v1?cx=cx&num=10&q=some%20search%20term",
      ).to_return(status: 200, body: json_text, headers: {})

      info = search.invoke(&progress_blk).to_json

      expect(search.results_count).to eq(2)
      expect(info).to include("title1")
      expect(info).to include("snippet1")
      expect(info).to include("some+search+term")
      expect(info).to include("title2")
      expect(info).to_not include("oops")
    end
  end
end
