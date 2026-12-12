# frozen_string_literal: true

describe DiscourseReactions::McpTools::SetReaction do
  fab!(:user)
  fab!(:post)

  let(:request_context) { instance_double(DiscourseMcp::RequestContext, guardian: user.guardian) }

  before do
    SiteSetting.discourse_reactions_enabled = true
    SiteSetting.discourse_reactions_enabled_reactions = "laughing"
  end

  def set_reaction(reaction)
    described_class.call(
      arguments: {
        "post_id" => post.id,
        "reaction" => reaction,
      },
      request_context:,
    )
  end

  it "reacts to the post" do
    expect(set_reaction("laughing")).to include(
      structuredContent: {
        post_id: post.id,
        reaction: "laughing",
      },
    )
    expect(DiscourseReactions::ReactionManager.reaction_value_for(user:, post:)).to eq("laughing")
  end

  it "rejects a reaction that is not enabled" do
    expect { set_reaction("disabled-reaction") }.to raise_error(DiscourseMcp::ToolError)
  end

  it "keeps a reaction added by an overlapping request" do
    overlapping_add = false
    first_request = ->(*, payload) do
      if !overlapping_add && payload[:sql].include?("pg_advisory_xact_lock")
        overlapping_add = true
        DiscourseReactions::ReactionManager.new(reaction_value: "laughing", user:, post:).toggle!
      end
    end

    ActiveSupport::Notifications.subscribed(first_request, "sql.mini_sql") do
      set_reaction("laughing")
    end

    expect(overlapping_add).to eq(true)
    expect(DiscourseReactions::ReactionManager.reaction_value_for(user:, post:)).to eq("laughing")
  end
end
