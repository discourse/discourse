# frozen_string_literal: true

RSpec.describe DiscourseAi::Mcp::ToolRegistry do
  before { enable_current_plugin }

  describe ".refresh!" do
    it "refreshes cached agent capabilities when a server adds or removes tools" do
      server = Fabricate(:ai_mcp_server, url: "https://mcp.example.com")
      agent = Fabricate(:ai_agent)
      agent.ai_mcp_servers << server
      AiMcpServer.stubs(:validate_hostname_public!).returns(true)
      names = ["search"]
      stub_request(:post, server.url).to_return do |request|
        result =
          if JSON.parse(request.body)["method"] == "server/discover"
            { supportedVersions: ["2026-07-28"], capabilities: { tools: {} } }
          else
            { tools: names.map { |name| { name: name, inputSchema: { type: "object" } } } }
          end
        { status: 200, body: { jsonrpc: "2.0", result: result }.to_json }
      end

      described_class.refresh!(server, raise_on_error: true)
      cached_agent = AiAgent.all_agents.find { |candidate| candidate.id == agent.id }
      expect(cached_agent.new.tools.map(&:name)).to include("search")

      names = ["pin_topic"]
      described_class.refresh!(server, raise_on_error: true)
      refreshed_agent = AiAgent.all_agents.find { |candidate| candidate.id == agent.id }
      expect(refreshed_agent.new.tools.map(&:name)).to include("pin_topic")
      expect(refreshed_agent.new.tools.map(&:name)).not_to include("search")
    end

    context "with an agent using the server" do
      fab!(:server) { Fabricate(:ai_mcp_server, url: "https://mcp.example.com") }
      fab!(:agent) { Fabricate(:ai_agent).tap { |a| a.ai_mcp_servers << server } }

      let(:tool_names) { %w[search pin_topic] }

      before do
        AiMcpServer.stubs(:validate_hostname_public!).returns(true)
        stub_request(:post, server.url).to_return do |request|
          result =
            if JSON.parse(request.body)["method"] == "server/discover"
              { supportedVersions: ["2026-07-28"], capabilities: { tools: {} } }
            else
              { tools: tool_names.map { |name| { name: name, inputSchema: { type: "object" } } } }
            end
          { status: 200, body: { jsonrpc: "2.0", result: result }.to_json }
        end
      end

      def agent_cache_invalidations(&block)
        MessageBus.track_publish(AiAgent.agent_cache.channel_name, &block)
      end

      it "invalidates cached agents when definitions change" do
        described_class.refresh!(server, raise_on_error: true)
        tool_names << "close_topic"

        expect(
          agent_cache_invalidations { described_class.refresh!(server, raise_on_error: true) },
        ).to be_present
      end

      it "keeps cached agents when definitions are unchanged" do
        described_class.refresh!(server, raise_on_error: true)

        expect(
          agent_cache_invalidations { described_class.refresh!(server, raise_on_error: true) },
        ).to be_empty
      end

      it "keeps cached agents when only the tool order changes" do
        described_class.refresh!(server, raise_on_error: true)
        tool_names.reverse!

        expect(
          agent_cache_invalidations { described_class.refresh!(server, raise_on_error: true) },
        ).to be_empty
      end

      it "keeps the agent cache populated after cold discovery during agent construction" do
        described_class.invalidate!(server.id)
        AiAgent.agent_cache.flush!

        agent_class = AiAgent.all_agents.find { |candidate| candidate.id == agent.id }
        expect(agent_class.new.tools.map(&:name)).to include("search", "pin_topic")
        expect(a_request(:post, server.url)).to have_been_made.at_least_once

        WebMock.reset_executed_requests!
        AiAgent.all_agents
        expect(a_request(:post, server.url)).not_to have_been_made
      end
    end

    it "ignores malformed entries while preserving valid tools" do
      server = Fabricate(:ai_mcp_server, url: "https://mcp.example.com")
      AiMcpServer.stubs(:validate_hostname_public!).returns(true)
      stub_request(:post, server.url).to_return do |request|
        result =
          if JSON.parse(request.body)["method"] == "server/discover"
            { supportedVersions: ["2026-07-28"], capabilities: { tools: {} } }
          else
            {
              tools: [
                { name: "malformed", annotations: [], inputSchema: { type: "object" } },
                { name: "search", inputSchema: { type: "object" } },
              ],
            }
          end
        { status: 200, body: { jsonrpc: "2.0", result: result }.to_json }
      end

      expect(described_class.refresh!(server)).to eq(
        [{ "name" => "search", "inputSchema" => { "type" => "object" } }],
      )
      expect(server.canonical_tools_for_serialization.pluck(:name)).to eq(["search"])
    end

    it "discovers and caches tools from a modern-only server" do
      server = Fabricate(:ai_mcp_server, url: "https://mcp.example.com")
      AiMcpServer.stubs(:validate_hostname_public!).returns(true)
      stub_request(:post, server.url).to_return do |request|
        result =
          if JSON.parse(request.body)["method"] == "server/discover"
            { supportedVersions: ["2026-07-28"], capabilities: { tools: {} } }
          else
            { tools: [{ name: "search", inputSchema: { type: "object" } }] }
          end
        { status: 200, body: { jsonrpc: "2.0", result: result }.to_json }
      end

      server.record_health_error!("Reconnect required")

      definitions = described_class.refresh!(server, raise_on_error: true)

      expect(definitions.pluck("name")).to eq(["search"])
      expect(server.reload.protocol_version).to eq("2026-07-28")
      expect(server.last_health_status).to eq("healthy")
      expect(server.last_health_error).to be_nil
      expect(
        a_request(:post, server.url).with do |request|
          JSON.parse(request.body)["method"] == "initialize"
        end,
      ).not_to have_been_made
    end
  end

  describe ".cache_key" do
    it "namespaces the cache by current multisite database" do
      RailsMultisite::ConnectionManagement.stubs(:current_db).returns("second")

      expect(described_class.cache_key(42)).to eq("discourse-ai:mcp-tools:v1:second:42")
    end
  end

  describe ".tool_classes_for_servers" do
    fab!(:first_server) { Fabricate(:ai_mcp_server, name: "Jira", auth_type: "none") }
    fab!(:second_server) { Fabricate(:ai_mcp_server, name: "GitHub") }

    it "loads the canonical tool by default and honors an explicitly selected legacy alias" do
      canonical = {
        "name" => "discourse_list_topics",
        "description" => "List topics",
        "inputSchema" => {
          "type" => "object",
        },
      }
      legacy =
        canonical.merge(
          "name" => "discourse_topic_list",
          "_meta" => {
            "discourse.org/canonicalToolName" => canonical["name"],
          },
        )
      described_class.stubs(:tool_definitions_for).with(first_server).returns([canonical, legacy])
      agent = Fabricate(:ai_agent)
      assignment = agent.ai_agent_mcp_servers.create!(ai_mcp_server: first_server)

      expect(described_class.tool_classes_for_servers([first_server]).map(&:tool_name)).to eq(
        [canonical["name"]],
      )
      expect(assignment.tools_for_serialization.pluck(:name)).to eq([canonical["name"]])
      expect(DiscourseAi::Mcp::WorkflowTool.find(first_server.id, legacy["name"]).name).to eq(
        legacy["name"],
      )

      assignment.update!(selected_tool_names: [legacy["name"]])
      selected =
        described_class.tool_classes_for_servers(
          [first_server],
          selected_tool_names_by_server: {
            first_server.id => assignment.selected_tool_names,
          },
        )
      expect(selected.map(&:tool_name)).to eq([legacy["name"]])
      expect(assignment.tools_for_serialization.pluck(:name)).to eq([legacy["name"]])
    end

    it "namespaces colliding tool names" do
      described_class
        .stubs(:tool_definitions_for)
        .with(first_server)
        .returns([{ "name" => "search", "description" => "Search Jira", "inputSchema" => {} }])
      described_class
        .stubs(:tool_definitions_for)
        .with(second_server)
        .returns([{ "name" => "search", "description" => "Search GitHub", "inputSchema" => {} }])

      classes =
        described_class.tool_classes_for_servers(
          [first_server, second_server],
          reserved_names: ["search"],
        )

      expect(classes.map { |klass| klass.signature[:name] }).to contain_exactly(
        "jira__search",
        "github__search",
      )
    end

    it "ignores disconnected oauth servers" do
      disconnected_oauth_server =
        Fabricate(
          :ai_mcp_server,
          name: "OAuth Docs",
          auth_type: "oauth",
          oauth_status: "disconnected",
        )

      described_class
        .stubs(:tool_definitions_for)
        .with(disconnected_oauth_server)
        .returns([{ "name" => "search", "description" => "Search docs", "inputSchema" => {} }])

      classes = described_class.tool_classes_for_servers([disconnected_oauth_server])

      expect(classes).to eq([])
    end

    it "filters tool classes by selected tool names" do
      described_class
        .stubs(:tool_definitions_for)
        .with(first_server)
        .returns(
          [
            { "name" => "search", "description" => "Search Jira", "inputSchema" => {} },
            { "name" => "create", "description" => "Create Jira", "inputSchema" => {} },
          ],
        )

      classes =
        described_class.tool_classes_for_servers(
          [first_server],
          selected_tool_names_by_server: {
            first_server.id => ["create"],
          },
        )

      expect(classes.map { |klass| klass.signature[:name] }).to eq(["create"])
    end
  end
end
