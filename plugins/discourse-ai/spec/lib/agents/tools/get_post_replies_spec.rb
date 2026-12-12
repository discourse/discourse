# frozen_string_literal: true

RSpec.describe DiscourseAi::Agents::Tools::GetPostReplies do
  fab!(:root, :post)
  fab!(:child) { Fabricate(:post, topic: root.topic) }
  fab!(:hidden_child) { Fabricate(:post, topic: root.topic, hidden: true) }
  fab!(:grandchild) { Fabricate(:post, topic: root.topic) }

  it "pages visible descendant IDs across a hidden intermediate reply" do
    PostReply.create!(post: root, reply: child)
    PostReply.create!(post: child, reply: hidden_child)
    PostReply.create!(post: hidden_child, reply: grandchild)
    tool =
      described_class.new(
        { post_id: root.id },
        llm: DiscourseAi::Agents::WorkflowTool::TOKEN_BUDGET,
        bot_user: Discourse.system_user,
      )

    stub_const(PostRepliesQuery, :DESCENDANT_PAGE_SIZE, 1) do
      first_page = tool.invoke
      expect(first_page[:replies]).to eq([{ id: child.id, level: 1 }])

      tool.parameters = {
        post_id: root.id,
        after_post_number: first_page[:meta].fetch(:next_after_post_number),
      }
      expect(tool.invoke).to include(replies: [{ id: grandchild.id, level: 3 }])
    end
  end

  it "skips unrelated posts and preserves links to posts moved earlier in the stream" do
    3.times { Fabricate(:post, topic: root.topic) }
    late_parent = Fabricate(:post, topic: root.topic)
    PostReply.create!(post: late_parent, reply: child)
    tool =
      described_class.new(
        { post_id: late_parent.id },
        llm: DiscourseAi::Agents::WorkflowTool::TOKEN_BUDGET,
        bot_user: Discourse.system_user,
      )

    stub_const(PostRepliesQuery, :DESCENDANT_PAGE_SIZE, 1) do
      expect(tool.invoke).to include(replies: [{ id: child.id, level: 1 }])
    end
  end

  it "returns a cursor from a full direct reply page" do
    PostReply.create!(post: root, reply: child)
    PostReply.create!(post: root, reply: grandchild)
    tool =
      described_class.new(
        { post_id: root.id, mode: "direct_replies" },
        llm: DiscourseAi::Agents::WorkflowTool::TOKEN_BUDGET,
        bot_user: Discourse.system_user,
      )

    stub_const(PostRepliesQuery, :DIRECT_REPLIES_LIMIT, 1) do
      expect(tool.invoke[:meta]).to include(next_after_post_number: child.post_number)
    end
  end
end
