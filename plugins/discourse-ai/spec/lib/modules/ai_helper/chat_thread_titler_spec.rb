# frozen_string_literal: true

RSpec.describe DiscourseAi::AiHelper::ChatThreadTitler do
  subject(:titler) { described_class.new(thread) }

  fab!(:thread, :chat_thread)
  fab!(:chat_message) { Fabricate(:chat_message, thread: thread) }
  fab!(:user)
  fab!(:llm_model)

  let(:chat_thread_titler_agent) do
    AiAgent.find_by(
      id: DiscourseAi::Agents::Agent.system_agents[DiscourseAi::Agents::ChatThreadTitler],
    ) ||
      Fabricate(
        :ai_agent,
        name: "Chat Thread Titler",
        system_prompt: "Generate a title",
        response_format: [{ "key" => "title", "type" => "string" }],
      )
  end

  before do
    enable_current_plugin
    assign_fake_provider_to(:ai_default_llm_model)
    SiteSetting.ai_helper_chat_thread_title_agent = chat_thread_titler_agent.id
  end

  describe "#suggested_title" do
    it "bails early if thread has no content" do
      empty_thread = Chat::Thread.new

      result = described_class.new(empty_thread).suggested_title

      expect(result).to be_nil
    end

    it "sends the author and message to the model and returns its title" do
      title = "Discussion about programming"

      DiscourseAi::Completions::Llm.with_prepared_responses([{ title: }]) do |_, _, prompts|
        expect(titler.suggested_title).to eq(title)
        message = prompts.first.messages.find { |entry| entry[:type] == :user }
        expect(message[:content]).to include(chat_message.message, chat_message.user.username)
      end
    end

    it "returns nil when agent is not found" do
      SiteSetting.ai_helper_chat_thread_title_agent = 999_999

      result = titler.suggested_title

      expect(result).to be_nil
    end
  end

  describe "title formatting" do
    def suggest_title(title)
      DiscourseAi::Completions::Llm.with_prepared_responses([{ title: }]) { titler.suggested_title }
    end

    it "picks the first when there are multiple" do
      titles = "The solitary horse\nThe horse etched in gold"
      expected_title = "The solitary horse"

      expect(suggest_title(titles)).to eq(expected_title)
    end

    it "cleans up double quotes enclosing the whole title" do
      titles = '"The solitary horse"'
      expected_title = "The solitary horse"

      expect(suggest_title(titles)).to eq(expected_title)
    end

    it "cleans up single quotes enclosing the whole title" do
      titles = "'The solitary horse'"
      expected_title = "The solitary horse"

      expect(suggest_title(titles)).to eq(expected_title)
    end

    it "leaves quotes in the middle of title" do
      titles = "The 'solitary' horse"
      expected_title = "The 'solitary' horse"

      expect(suggest_title(titles)).to eq(expected_title)
    end

    it "leaves mismatched quotes intact" do
      titles = %("The solitary horse')

      expect(suggest_title(titles)).to eq(titles)
    end

    it "truncates long titles" do
      titles = "O cavalo trota pelo campo" + " Pocotó" * 100

      expect(suggest_title(titles).size).to be <= 100
    end
  end
end
