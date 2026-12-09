# frozen_string_literal: true

describe DiscourseAi::Agents::ToolDiscovery do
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
    discovery = described_class.for([custom_tool, tools::ListCategories], forced_tools: [])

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

  it "can defer a tool that still inherits from the previous base class after a reload" do
    tools = DiscourseAi::Agents::Tools
    retained_tool = Class.new(tools::Tool)

    expect(described_class.deferable?(retained_tool)).to eq(true)

    stub_const(tools, :Tool, tools::Tool.dup) do
      expect(described_class.deferable?(retained_tool)).to eq(true)
    end
  end
end
