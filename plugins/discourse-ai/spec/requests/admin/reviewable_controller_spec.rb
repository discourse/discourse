# frozen_string_literal: true

RSpec.describe ReviewablesController do
  fab!(:post1, :post)
  fab!(:post2, :post)
  fab!(:admin)
  fab!(:llm_model)

  fab!(:reviewable) do
    Reviewable.create!(
      target: post1,
      topic: post2.topic,
      type: ReviewablePost,
      created_by: admin,
      status: Reviewable.statuses[:pending],
    )
  end

  fab!(:reviewable2) do
    Reviewable.create!(
      target: post2,
      topic: post2.topic,
      type: ReviewablePost,
      created_by: admin,
      status: Reviewable.statuses[:pending],
    )
  end

  fab!(:ai_spam_log_missed) do
    AiSpamLog.create!(is_spam: false, post_id: post1.id, llm_model_id: llm_model.id)
  end

  before { enable_current_plugin }

  # we amend the behavior with a custom filter so we need to confirm it works
  it "properly applies custom filter" do
    sign_in(admin)

    get '/review.json?additional_filters={"ai_spam_false_negative":true}'
    expect(response.status).to eq(200)

    json = JSON.parse(response.body)
    expect(json["reviewables"].length).to eq(1)

    get "/review.json"
    expect(response.status).to eq(200)
    json = JSON.parse(response.body)
    expect(json["reviewables"].length).to eq(2)
  end

  it "requires a browser user to resolve an Agent tool approval" do
    tool_action =
      AiToolAction.create!(
        tool_name: "close_topic",
        bot_user_id: Discourse.system_user.id,
        ai_agent: Fabricate(:ai_agent),
        tool_parameters: {
        },
      )
    approval =
      ReviewableAiToolAction.needs_review!(target: tool_action, created_by: Discourse.system_user)
    key = Fabricate(:api_key, user: admin)
    path = "/review/#{approval.id}/perform/reject.json"

    put path, params: { version: approval.version }, headers: { HTTP_API_KEY: key.key }

    expect(response.status).to eq(403)
    expect(approval.reload).to be_pending

    sign_in(admin)
    put path, params: { version: approval.version }

    expect(response.status).to eq(200)
    expect(approval.reload).to be_rejected
  end

  it "returns the proposed reply without its internal destination audience" do
    raw = "A reply proposed for the current recipients."
    tool_action =
      AiToolAction.create!(
        tool_name: "discourse_reply_private_message",
        bot_user_id: Discourse.system_user.id,
        ai_agent: Fabricate(:ai_agent),
        tool_parameters: {
          topic_id: post1.topic_id,
          raw:,
          approval_audience_group_ids: [Group::AUTO_GROUPS[:staff]],
          approval_audience_user_ids: [admin.id],
          approval_reply_parent: [post1.id, post1.post_type],
        },
      )
    approval =
      ReviewableAiToolAction.needs_review!(target: tool_action, created_by: Discourse.system_user)

    sign_in(admin)
    get "/review/#{approval.id}.json"

    expect(response.parsed_body.dig("reviewable", "tool_parameters")).to eq(
      "topic_id" => post1.topic_id,
      "raw" => raw,
    )
  end

  it "returns only display fields from an approved theme action's execution" do
    action =
      AiToolAction.create!(
        tool_name: "discourse_install_theme",
        bot_user_id: Discourse.system_user.id,
        ai_agent: Fabricate(:ai_agent),
        tool_parameters: {
        },
      )
    approval =
      ReviewableAiToolAction.needs_review!(
        target: action,
        created_by: Discourse.system_user,
        reviewable_by_moderator: true,
        payload: {
          tool_execution: {
            status: "succeeded",
            performer_id: admin.id,
            result: {
              theme: {
                name: "Example theme",
                id: 42,
                remote_theme_id: 123,
              },
            },
          },
        },
      )
    approval.update!(status: :approved)

    sign_in(admin)
    get "/review/#{approval.id}.json"
    expect(response.status).to eq(200)
    expect(response.parsed_body.dig("reviewable", "execution")).to eq(
      "status" => "succeeded",
      "theme_name" => "Example theme",
    )

    sign_in(Fabricate(:moderator))
    get "/review/#{approval.id}.json"
    expect(response.status).to eq(200)
    expect(response.parsed_body.dig("reviewable", "execution")).to eq("status" => "succeeded")
  end

  describe "AI triage filters" do
    fab!(:automation) { Fabricate(:automation, name: "Politics check", script: "llm_triage") }
    fab!(:agent_automation) do
      Fabricate(:automation, name: "Sensitive content check", script: "llm_agent_triage")
    end

    before do
      reviewable.add_score(
        Discourse.system_user,
        ReviewableScore.types[:needs_approval],
        reason: "llm_triage",
        context: DiscourseAi::Automation.triage_automation_score_context(automation.id),
        force_review: true,
      )
    end

    it "adds AI triage to Type and automation names to Reason" do
      sign_in(admin)

      get "/review.json"

      expect(response.status).to eq(200)
      expect(response.parsed_body.dig("meta", "reviewable_types")).to include("discourse_ai:triage")
      expect(response.parsed_body.dig("meta", "score_types")).to include(
        { "id" => "ai_triage_automation:#{automation.id}", "name" => automation.name },
        { "id" => "ai_triage_automation:#{agent_automation.id}", "name" => agent_automation.name },
      )
    end

    it "hides AI triage filters when the plugin is disabled on the current site" do
      SiteSetting.discourse_ai_enabled = false
      sign_in(admin)

      get "/review.json"

      expect(response.status).to eq(200)
      expect(response.parsed_body.dig("meta", "reviewable_types")).not_to include(
        "discourse_ai:triage",
      )
      expect(response.parsed_body.dig("meta", "score_types")).not_to include(
        { "id" => "ai_triage_automation:#{automation.id}", "name" => automation.name },
      )
    end

    it "filters by AI triage Type and automation Reason" do
      reviewable2.add_score(
        Fabricate(:user),
        ReviewableScore.types[:notify_moderators],
        context: DiscourseAi::Automation.triage_automation_score_context(automation.id),
        force_review: true,
      )
      sign_in(admin)

      get "/review.json?type=discourse_ai:triage"
      expect(response.status).to eq(200)
      ids = response.parsed_body["reviewables"].map { |json| json["id"] }
      expect(ids).to contain_exactly(reviewable.id)

      get "/review.json?score_type=ai_triage_automation:#{automation.id}"
      expect(response.status).to eq(200)
      ids = response.parsed_body["reviewables"].map { |json| json["id"] }
      expect(ids).to contain_exactly(reviewable.id)

      get "/review.json?score_type=ai_triage_automation:#{automation.id + 1}"
      expect(response.status).to eq(200)
      expect(response.parsed_body["reviewables"]).to be_empty
    end

    it "ignores malformed filter values instead of failing" do
      sign_in(admin)

      ["true", "[1]", "{\"x\":1}", "\"1 OR 1=1 --\"", "0", "1.9", "\"junk\""].each do |malformed|
        get "/review.json?additional_filters={\"ai_triage_automation_id\":#{CGI.escape(malformed)}}"
        expect(response.status).to eq(200)
        expect(response.parsed_body["reviewables"].length).to eq(2)
      end
    end
  end
end
