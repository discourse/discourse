# frozen_string_literal: true

describe DiscourseAi::Agents::ToolDiscovery do
  before { SiteSetting.ai_tool_discovery_min_tokens = 0 }

  it "loads every tool upfront until their definitions reach the token threshold" do
    tools = [DiscourseAi::Agents::Tools::ListCategories, DiscourseAi::Agents::Tools::ListTags]
    tokens =
      tools.sum do |tool|
        DiscourseAi::Tokenizer::OpenAiCl100kTokenizer.size(tool.signature.to_json)
      end

    SiteSetting.ai_tool_discovery_min_tokens = tokens + 1
    expect(described_class.for(tools, forced_tools: [])).to be_nil

    SiteSetting.ai_tool_discovery_min_tokens = tokens
    expect(described_class.for(tools, forced_tools: []).active_tools).to eq(
      [DiscourseAi::Agents::Tools::ToolDiscovery],
    )
  end

  it "finds a custom tool that the model can already call" do
    record =
      Fabricate(
        :ai_tool,
        name: "Run read-only SQL",
        tool_name: "run_readonly_sql",
        description: "Run a read-only BigQuery query",
      )
    tools = DiscourseAi::Agents::Tools
    custom_tool = tools::Custom.class_instance(record.id)
    discovery =
      described_class.for([custom_tool, tools::ListCategories], forced_tools: [custom_tool])

    expect(discovery.active_tools).to contain_exactly(custom_tool, tools::ToolDiscovery)
    expect(discovery.lookup(%w[run_readonly_sql BigQuery])).to eq(
      results: [
        { query: "run_readonly_sql", available: "run_readonly_sql" },
        {
          query: "bigquery",
          candidates: [
            { name: "run_readonly_sql", description: record.description, available: true },
          ],
        },
      ],
    )
    expect(discovery.active_tools).to contain_exactly(custom_tool, tools::ToolDiscovery)
  end

  it "finds a tool for the named system among tools with generic matching names" do
    record =
      Fabricate(
        :ai_tool,
        tool_name: "run_readonly_sql",
        description: "Run a readonly query on BigQuery",
        script: "function invoke() { return 'ok'; }",
      )
    tools = DiscourseAi::Agents::Tools
    warehouse_tool = tools::Custom.class_instance(record.id)
    workflow_tools =
      {
        "data_table_query" => "Reads rows from a workflow data table",
        "data_table_schema" => "Lists the workflow data tables this agent can use",
        "data_table_write" => "Inserts, updates, or deletes rows in a workflow data table",
      }.map do |name, description|
        Class.new(tools::Tool) { define_singleton_method(:signature) { { name:, description: } } }
      end
    discovery =
      described_class.for(
        [warehouse_tool, tools::ReadSiteSetting, *workflow_tools],
        forced_tools: [],
      )

    result = discovery.lookup(["query bigquery table site_activation_events"])
    expect(result[:results].first[:candidates].pluck(:name)).to include(record.tool_name)
  end

  it "loads the selected follow-up tool referenced by a connector tool" do
    tools = DiscourseAi::Agents::Tools
    search =
      tools::Mcp.class_instance(
        1,
        "search_docs",
        { "description" => "Search guides. Use `fetch_doc` to read the result." },
      )
    fetch = tools::Mcp.class_instance(1, "fetch_doc", {})
    list = tools::Mcp.class_instance(1, "list_docs", { "description" => 42 })
    other_fetch = tools::Mcp.class_instance(2, "fetch_doc", {}, function_name: "other_fetch_doc")
    discovery = described_class.for([search, fetch, list, other_fetch], forced_tools: [])

    expect(discovery.active_tools).to contain_exactly(tools::ToolDiscovery)

    expect(discovery.lookup(["search_docs"])).to eq(
      results: [{ query: "search_docs", loaded: "search_docs" }],
    )
    expect(discovery.active_tools).to contain_exactly(tools::ToolDiscovery, search, fetch)
    expect(discovery.lookup([list.name])).to eq(results: [{ query: list.name, loaded: list.name }])
  end

  it "finds a deferred tool by a term inside a description without word spaces" do
    record =
      Fabricate(
        :ai_tool,
        name: "Reporting helper",
        tool_name: "reporting_helper",
        description: "查询仓库库存与采购明细",
        script: "function invoke() { return 'ok'; }",
      )
    custom_tool = DiscourseAi::Agents::Tools::Custom.class_instance(record.id)
    discovery = described_class.for([custom_tool], forced_tools: [])

    expect(discovery.lookup(%w[库存 port])).to eq(
      results: [
        { query: "库存", candidates: [{ name: record.tool_name, description: record.description }] },
        { query: "port", candidates: [] },
      ],
    )
  end

  it "keeps Thai tone marks with their terms when matching descriptions" do
    billing =
      Fabricate(
        :ai_tool,
        name: "Billing helper",
        tool_name: "billing_helper",
        description: "รายงานค่าธรรมเนียมการจัดส่ง",
        script: "function invoke() { return 'ok'; }",
      )
    language =
      Fabricate(
        :ai_tool,
        name: "Language helper",
        tool_name: "language_helper",
        description: "แสดงภาษาไทย",
        script: "function invoke() { return 'ok'; }",
      )
    tools =
      [billing, language].map do |record|
        DiscourseAi::Agents::Tools::Custom.class_instance(record.id)
      end
    discovery = described_class.for(tools, forced_tools: [])

    expect(discovery.lookup(["ค่า"])).to eq(
      results: [
        {
          query: "ค่า",
          candidates: [{ name: billing.tool_name, description: billing.description }],
        },
      ],
    )
  end

  it "prioritizes a deferred tool over an equally relevant active tool" do
    tools = DiscourseAi::Agents::Tools
    discovery =
      described_class.for(
        [tools::CreateCategory, tools::GetCategory],
        forced_tools: [tools::CreateCategory],
      )

    stub_const(described_class, :MAX_CANDIDATES, 1) do
      result = discovery.lookup(["category details"])
      expect(result[:results].first[:candidates].pluck(:name)).to eq([tools::GetCategory.name])
    end
  end
end
