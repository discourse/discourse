# frozen_string_literal: true

RSpec.shared_context "with scripted tool replies" do
  def reply_with_tool(bot, tool, context)
    context.user ||= bot.bot_user
    context.messages = [{ type: :user, content: "Use the tool" }]
    call =
      DiscourseAi::Completions::ToolCall.new(
        id: "call_1",
        name: tool.name,
        parameters: tool.parameters,
      )
    allow(bot.agent).to receive(:find_tool) do |partial, **|
      tool if partial.is_a?(DiscourseAi::Completions::ToolCall)
    end

    DiscourseAi::Completions::Llm.with_prepared_responses([call, "Done"]) do
      reply = bot.reply(context) { |_| }
      JSON.parse(reply.find { |entry| entry[2] == "tool" }.first, symbolize_names: true)
    end
  end
end
