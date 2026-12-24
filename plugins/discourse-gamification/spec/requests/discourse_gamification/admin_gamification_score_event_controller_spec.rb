# frozen_string_literal: true

RSpec.describe DiscourseGamification::AdminGamificationScoreEventController do
  shared_context "with an API key" do
    fab!(:admin)
    fab!(:user)
    let(:api_key) { Fabricate(:api_key, user: admin) }
    let!(:api_key_scope) do
      Fabricate(
        :api_key_scope,
        api_key_id: api_key.id,
        resource: "gamification",
        action: "create_score_events",
      )
    end
    fab!(:score_event) do
      DiscourseGamification::GamificationScoreEvent.create!(
        user: user,
        date: Date.current,
        points: 5,
      )
    end

    let(:headers) { { "Api-Key" => api_key.key } }
    let(:create_params) do
      { user_id: user.id, date: Date.current, points: 10, description: "Contest prize" }
    end

    before { SiteSetting.discourse_gamification_enabled = true }
  end

  shared_context "with calculated score events" do
    fab!(:category)

    let(:current_user) { Fabricate(:admin) }
    let(:another_user) { Fabricate(:user) }
    let(:score_events) { [] }
    let!(:leaderboard) { Fabricate(:gamification_leaderboard, created_by_id: current_user.id) }

    before do
      SiteSetting.discourse_gamification_enabled = true

      score_events << DiscourseGamification::GamificationScoreEvent.create!(
        user_id: current_user.id,
        date: Date.today,
        points: 7,
      )

      score_events << DiscourseGamification::GamificationScoreEvent.create!(
        user_id: current_user.id,
        date: Date.yesterday,
        points: 17,
      )

      score_events << DiscourseGamification::GamificationScoreEvent.create!(
        user_id: another_user.id,
        date: Date.yesterday,
        points: 27,
      )

      DiscourseGamification::GamificationLeaderboardScore.calculate_all(
        since_date: 10.days.ago.midnight,
      )
      sign_in(current_user)
    end
  end

  describe "#show" do
    context "with an API key" do
      include_context "with an API key"

      it "reads score events with the read scope" do
        api_key_scope.update!(action: "read_score_events")

        get "/admin/plugins/gamification/score_events.json",
            params: {
              user_id: user.id,
            },
            headers: headers

        expect(response.status).to eq(200)
        expect(response.parsed_body["events"].map { |event| event["id"] }).to eq([score_event.id])
      end

      it "rejects a create-only key" do
        get "/admin/plugins/gamification/score_events.json", headers: headers

        expect(response.status).to eq(404)
      end
    end

    context "when signed in as an admin" do
      include_context "with calculated score events"

      it "returns users and their calculated scores" do
        get "/admin/plugins/gamification/score_events.json"
        expect(response.status).to eq(200)
        expect(response.parsed_body["events"].length).to eq(score_events.size)
        expect(response.parsed_body["events"][0]["points"]).to eq(score_events[0].points)
      end

      it "returns users and their calculated scores for a specific date" do
        get "/admin/plugins/gamification/score_events.json?date=#{Date.today}"
        expect(response.status).to eq(200)
        expect(response.parsed_body["events"].length).to eq(1)
        expect(response.parsed_body["events"][0]["points"]).to eq(7)
      end

      it "returns users and their calculated scores for a specific user" do
        get "/admin/plugins/gamification/score_events.json?user_id=#{current_user.id}"
        expect(response.status).to eq(200)
        expect(response.parsed_body["events"].length).to eq(2)
        expect(response.parsed_body["events"].map { it["points"] }.sum).to eq(24)
      end

      it "returns users and their calculated scores for a specific user and date" do
        get "/admin/plugins/gamification/score_events.json?user_id=#{another_user.id}&date=#{Date.today}"
        expect(response.status).to eq(200)
        expect(response.parsed_body["events"].length).to eq(0)
      end

      it "returns users and their calculated scores for a event id" do
        get "/admin/plugins/gamification/score_events.json?id=#{score_events.last.id}"
        expect(response.status).to eq(200)
        expect(response.parsed_body["events"].length).to eq(1)
        expect(response.parsed_body["events"][0]["id"]).to eq(score_events.last.id)
      end
    end
  end

  describe "#create" do
    context "with an API key" do
      include_context "with an API key"

      it "awards points with the create scope" do
        expect {
          post "/admin/plugins/gamification/score_events.json",
               params: create_params,
               headers: headers
        }.to change { DiscourseGamification::GamificationScoreEvent.count }.by(1)

        expect(response.status).to eq(200)
        expect(response.parsed_body).to include(
          "user_id" => user.id,
          "points" => 10,
          "description" => "Contest prize",
        )
      end

      shared_examples "rejecting score creation without permission" do |expected_status:|
        it "rejects the request without creating a score event" do
          expect {
            post "/admin/plugins/gamification/score_events.json",
                 params: create_params,
                 headers: headers
          }.not_to change { DiscourseGamification::GamificationScoreEvent.count }

          expect(response.status).to eq(expected_status)
        end
      end

      context "with a key restricted to reading score events" do
        before { api_key_scope.update!(action: "read_score_events") }

        include_examples "rejecting score creation without permission", expected_status: 404
      end

      context "with a key restricted to updating score events" do
        before { api_key_scope.update!(action: "update_score_events") }

        include_examples "rejecting score creation without permission", expected_status: 404
      end

      context "with a regular user's key" do
        before { api_key.update!(user: Fabricate(:user)) }

        include_examples "rejecting score creation without permission", expected_status: 404
      end

      context "with a moderator's key" do
        before { api_key.update!(user: Fabricate(:moderator)) }

        include_examples "rejecting score creation without permission", expected_status: 403
      end

      it "rejects a key with an unrelated scope" do
        api_key_scope.update!(resource: "topics", action: "write")

        expect {
          post "/admin/plugins/gamification/score_events.json",
               params: create_params,
               headers: headers
        }.not_to change { DiscourseGamification::GamificationScoreEvent.count }

        expect(response.status).to eq(404)
      end

      it "rejects requests when the plugin is disabled" do
        SiteSetting.discourse_gamification_enabled = false

        expect {
          post "/admin/plugins/gamification/score_events.json",
               params: create_params,
               headers: headers
        }.not_to change { DiscourseGamification::GamificationScoreEvent.count }

        expect(response.status).to eq(404)
      end
    end

    context "when signed in as an admin" do
      include_context "with calculated score events"

      it "affects user scores when a score event is created" do
        post "/admin/plugins/gamification/score_events.json",
             params: {
               points: 10,
               user_id: another_user.id,
               date: Date.today,
             }
        expect(response.status).to eq(200)

        DiscourseGamification::GamificationLeaderboardScore.calculate_all(
          since_date: 10.days.ago.midnight,
        )
        user_score =
          DiscourseGamification::GamificationLeaderboardScore.where(
            user_id: another_user.id,
            leaderboard_id: leaderboard.id,
          ).sum(:score)
        expect(user_score).to eq(37)
      end

      it "assigns the score event to a category" do
        post "/admin/plugins/gamification/score_events.json",
             params: {
               points: 10,
               user_id: another_user.id,
               date: Date.today,
               category_id: category.id,
             }

        expect(response.status).to eq(200)
        expect(response.parsed_body["category_id"]).to eq(category.id)
        expect(DiscourseGamification::GamificationScoreEvent.last.category_id).to eq(category.id)
      end

      it "rejects a category that does not exist" do
        expect {
          post "/admin/plugins/gamification/score_events.json",
               params: {
                 points: 10,
                 user_id: another_user.id,
                 date: Date.today,
                 category_id: "abc",
               }
        }.not_to change { DiscourseGamification::GamificationScoreEvent.count }

        expect(response.status).to eq(422)
      end
    end
  end

  describe "#update" do
    context "with an API key" do
      include_context "with an API key"

      it "updates score events with the update scope" do
        api_key_scope.update!(action: "update_score_events")

        put "/admin/plugins/gamification/score_events.json",
            params: {
              id: score_event.id,
              points: 20,
            },
            headers: headers

        expect(response.status).to eq(200)
        expect(score_event.reload.points).to eq(20)
      end

      it "rejects a create-only key" do
        put "/admin/plugins/gamification/score_events.json",
            params: {
              id: score_event.id,
              points: 20,
            },
            headers: headers

        expect(response.status).to eq(404)
        expect(score_event.reload.points).to eq(5)
      end
    end

    context "when signed in as an admin" do
      include_context "with calculated score events"

      it "affects user scores when a score event is deleted" do
        put "/admin/plugins/gamification/score_events.json",
            params: {
              id: score_events.last.id,
              points: 13,
              user_id: another_user.id,
              date: Date.yesterday,
            }
        expect(response.status).to eq(200)

        DiscourseGamification::GamificationLeaderboardScore.calculate_all(
          since_date: 10.days.ago.midnight,
        )

        user_score =
          DiscourseGamification::GamificationLeaderboardScore.where(
            user_id: another_user.id,
            leaderboard_id: leaderboard.id,
          ).sum(:score)
        expect(user_score).to eq(13)
      end

      it "keeps the category when omitted and clears it when blank" do
        event = score_events.last

        put "/admin/plugins/gamification/score_events.json",
            params: {
              id: event.id,
              points: 13,
              category_id: category.id,
            }

        expect(response.status).to eq(200)
        expect(event.reload.category_id).to eq(category.id)

        put "/admin/plugins/gamification/score_events.json", params: { id: event.id, points: 14 }

        expect(event.reload.category_id).to eq(category.id)

        put "/admin/plugins/gamification/score_events.json",
            params: {
              id: event.id,
              points: 14,
              category_id: "",
            }

        expect(event.reload.category_id).to be_nil
      end

      it "updates points after the assigned category is deleted" do
        event = score_events.last
        event.update!(category_id: category.id)
        category.destroy!

        put "/admin/plugins/gamification/score_events.json", params: { id: event.id, points: 14 }

        expect(response.status).to eq(200)
        expect(event.reload.points).to eq(14)
      end
    end
  end
end
