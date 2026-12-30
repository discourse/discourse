# frozen_string_literal: true

RSpec.describe "Reviewable AI tool action visibility" do
  fab!(:ai_agent)
  fab!(:group)
  fab!(:category)
  fab!(:topic) { Fabricate(:topic, category:) }
  fab!(:category_moderator) { Fabricate(:user, groups: [group]) }

  include_context "with AI bot enabled"

  before do
    SiteSetting.enable_category_group_moderation = true
    SiteSetting.whispers_allowed_groups = Group::AUTO_GROUPS[:staff].to_s
    Fabricate(:category_moderation_group, category:, group:)
  end

  def create_approval(post, whisper: false, reviewable_by_moderator: true)
    action =
      AiToolAction.create!(
        tool_name: "close_topic",
        tool_parameters: {
          topic_id: topic.id,
          closed: true,
        },
        tool_options: {
        },
        ai_agent:,
        bot_user_id: Discourse.system_user.id,
        post_id: post.id,
      )
    reviewable =
      ReviewableAiToolAction.needs_review!(
        target: action,
        created_by: Discourse.system_user,
        reviewable_by_moderator:,
        payload: {
          whisper:,
        },
      )
    reviewable.add_score(
      Discourse.system_user,
      ReviewableScore.types[:needs_approval],
      force_review: true,
    )
    reviewable
  end

  it "only lists approvals the category moderator can see" do
    regular = create_approval(Fabricate(:post, topic:))
    create_approval(Fabricate(:post, topic:, post_type: Post.types[:whisper]))
    create_approval(Fabricate(:post, topic:), whisper: true)
    create_approval(Fabricate(:post, topic:), reviewable_by_moderator: false)
    sign_in(category_moderator)

    get "/review.json", params: { type: "ReviewableAiToolAction" }

    expect(response.status).to eq(200)
    expect(response.parsed_body["reviewables"].map { |item| item["id"] }).to contain_exactly(
      regular.id,
    )
  end
end
