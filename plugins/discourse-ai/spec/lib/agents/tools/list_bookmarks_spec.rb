# frozen_string_literal: true

describe DiscourseAi::Agents::Tools::ListBookmarks do
  fab!(:user)

  before { enable_current_plugin }

  def tool_for(context)
    described_class.new({}, bot_user: Discourse.system_user, llm: nil, context:)
  end

  it "lists the requester's own bookmarks without private messages" do
    bookmark = Fabricate(:bookmark, user:)
    Fabricate(:bookmark)
    message = Fabricate(:private_message_post, user:)
    Fabricate(:bookmark, user:, bookmarkable: message)

    expect(described_class.name).to eq("discourse_bookmark_list")
    expect(described_class.available_for_context?(private_conversation_context(user))).to eq(true)
    expect(tool_for(private_conversation_context(user)).invoke[:bookmarks]).to contain_exactly(
      include(id: bookmark.id, name: bookmark.name),
    )
  end
end
