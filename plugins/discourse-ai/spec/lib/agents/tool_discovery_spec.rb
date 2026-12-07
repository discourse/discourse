# frozen_string_literal: true

describe DiscourseAi::Agents::ToolDiscovery do
  it "can defer a tool that still inherits from the previous base class after a reload" do
    tools = DiscourseAi::Agents::Tools
    retained_tool = Class.new(tools::Tool)

    expect(described_class.deferable?(retained_tool)).to eq(true)

    stub_const(tools, :Tool, tools::Tool.dup) do
      expect(described_class.deferable?(retained_tool)).to eq(true)
    end
  end
end
