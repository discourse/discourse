# frozen_string_literal: true

require "rails_helper"

RSpec.describe AiTool, ".presets (TinyFish)" do
  fab!(:llm_model)
  fab!(:bot_user, :admin)
  fab!(:ai_secret)

  let(:llm) { DiscourseAi::Completions::Llm.proxy(llm_model) }
  let(:preset) { AiTool.presets.find { |candidate| candidate[:preset_id] == preset_id } }
  let(:tool) do
    AiTool
      .create!(
        preset.slice(
          :name,
          :tool_name,
          :description,
          :parameters,
          :secret_contracts,
          :script,
          :summary,
        ).merge(created_by: bot_user),
      )
      .tap do |ai_tool|
        ai_tool.secret_bindings.create!(alias: "tinyfish_api_key", ai_secret: ai_secret)
      end
  end
  let(:key_header) { { "X-Api-Key" => ai_secret.secret } }

  before { enable_current_plugin }

  def run_tool(parameters)
    tool.runner(parameters, llm: llm, bot_user: bot_user).invoke
  end

  describe "web_search_tinyfish" do
    let(:preset_id) { "web_search_tinyfish" }
    let(:search_url) { "https://api.search.tinyfish.ai/?query=discourse%20%26%20ai" }

    it "sends the query with the key in a header and returns up to 10 results" do
      results =
        (1..12).map do |i|
          {
            position: i,
            title: "Result #{i}",
            url: "https://example.com/#{i}",
            snippet: "Snippet #{i}",
          }
        end
      results[0][:url] = ""
      request =
        stub_request(:get, search_url).with(headers: key_header).to_return(
          status: 200,
          body: { query: "discourse & ai", results: results }.to_json,
        )

      result = run_tool("query" => "discourse & ai")

      expect(request).to have_been_requested.once
      expect(result["query"]).to eq("discourse & ai")
      expect(result["results"].length).to eq(10)
      expect(result["results"].first).to eq(
        "title" => "Result 2",
        "url" => "https://example.com/2",
        "snippet" => "Snippet 2",
      )
    end

    it "returns an error for rejected keys, rate limits and unreadable responses" do
      [
        [401, "{}", "TinyFish rejected the API key"],
        [402, "{}", "The TinyFish account has no balance left"],
        [403, "{}", "TinyFish search failed with status 403"],
        [429, "{}", "TinyFish search is rate limited, try again shortly"],
        [500, "{}", "TinyFish search failed with status 500"],
        [200, "<html>oops</html>", "TinyFish search returned an unreadable response"],
      ].each do |status, body, error|
        stub_request(:get, search_url).to_return(status: status, body: body)

        expect(run_tool("query" => "discourse & ai")).to eq("error" => error)
      end
    end
  end

  describe "browse_web_tinyfish" do
    let(:preset_id) { "browse_web_tinyfish" }
    let(:page_url) { "https://example.com/post" }

    it "posts the URL to Fetch and returns the page as markdown" do
      request =
        stub_request(:post, "https://api.fetch.tinyfish.ai")
          .with(headers: key_header) do |req|
            req.body == { urls: [page_url], format: "markdown", per_url_timeout_ms: 4000 }.to_json
          end
          .to_return(
            status: 200,
            body: {
              results: [{ url: page_url, title: "A post", text: "Body text" }],
              errors: [],
            }.to_json,
          )

      expect(run_tool("url" => page_url)).to eq("# A post\n\nBody text")
      expect(request).to have_been_requested.once
    end

    it "reports pages TinyFish could not read" do
      stub_request(:post, "https://api.fetch.tinyfish.ai").to_return(
        status: 200,
        body: {
          results: [],
          errors: [{ url: page_url, error: "page_not_found", status: 404 }],
        }.to_json,
      )

      expect(run_tool("url" => page_url)).to eq(
        "error" => "Could not read #{page_url}: page_not_found",
      )
    end

    it "returns an error when the request times out" do
      stub_request(:post, "https://api.fetch.tinyfish.ai").to_timeout

      expect(run_tool("url" => page_url)).to eq(
        "error" => "Could not read #{page_url}: no response from TinyFish",
      )
    end

    it "returns an error for rejected keys and other failed requests" do
      [
        [401, "TinyFish rejected the API key"],
        [402, "The TinyFish account has no balance left"],
        [403, "TinyFish fetch failed with status 403"],
      ].each do |status, error|
        stub_request(:post, "https://api.fetch.tinyfish.ai").to_return(status: status, body: "{}")

        expect(run_tool("url" => page_url)).to eq("error" => error)
      end
    end
  end
end
