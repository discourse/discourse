# frozen_string_literal: true

RSpec.describe DiscourseGamification::AdminGamificationLeaderboardController do
  fab!(:admin)

  before do
    SiteSetting.discourse_gamification_enabled = true
    sign_in(admin)
  end

  describe "#index" do
    # parity: plugin-gamification.leaderboards.list.json
    it "includes the creator of each leaderboard" do
      leaderboard = Fabricate(:gamification_leaderboard, created_by_id: admin.id)

      get "/admin/plugins/discourse-gamification/leaderboards.json"

      expect(response.status).to eq(200)
      serialized =
        response.parsed_body["gamification_leaderboards"].find { _1["id"] == leaderboard.id }
      expect(serialized["created_by"]).to include("id" => admin.id, "username" => admin.username)
    end

    it "omits the creator when the user no longer exists" do
      leaderboard = Fabricate(:gamification_leaderboard, created_by_id: admin.id)
      leaderboard.update_columns(created_by_id: -999_999)

      get "/admin/plugins/discourse-gamification/leaderboards.json"

      expect(response.status).to eq(200)
      serialized =
        response.parsed_body["gamification_leaderboards"].find { _1["id"] == leaderboard.id }
      expect(serialized["created_by"]).to be_nil
    end
  end

  describe "#create" do
    # parity: plugin-gamification.leaderboards.create.json
    it "creates leaderboard and enqueues score recalculation" do
      expect(Jobs::RecalculateLeaderboardScores.jobs.size).to eq(0)

      expect do
        post "/admin/plugins/gamification/leaderboard.json",
             params: {
               name: "Test",
               created_by_id: admin.id,
             }
      end.to change { DiscourseGamification::GamificationLeaderboard.count }.by(1)

      expect(response.status).to eq(200)
      expect(response.parsed_body).to include("name" => "Test", "created_by_id" => admin.id)

      job_data = Jobs::RecalculateLeaderboardScores.jobs.first["args"].first
      expect(job_data).to include("leaderboard_id" => response.parsed_body["id"])
    end

    # parity: plugin-gamification.leaderboards.create.invalid
    it "returns the validation errors when the name is reserved" do
      expect do
        post "/admin/plugins/gamification/leaderboard.json",
             params: {
               name: "new",
               created_by_id: admin.id,
             }
      end.not_to change { DiscourseGamification::GamificationLeaderboard.count }

      expect(response.status).to eq(422)
      expect(response.parsed_body["errors"]).to eq(["Name new is reserved."])
      expect(Jobs::RecalculateLeaderboardScores.jobs).to be_empty
    end
  end

  describe "#update" do
    # parity: plugin-gamification.leaderboards.update.json
    it "updates leaderboard and enqueues positions refresh" do
      leaderboard = Fabricate(:gamification_leaderboard, created_by_id: admin.id)

      expect(Jobs::RefreshLeaderboardPositions.jobs.size).to eq(0)

      put "/admin/plugins/gamification/leaderboard/#{leaderboard.id}.json",
          params: {
            name: "New Name",
          }

      expect(response.status).to eq(200)
      expect(leaderboard.reload.name).to eq("New Name")

      job_data = Jobs::RefreshLeaderboardPositions.jobs.first["args"].first
      expect(job_data).to include("leaderboard_id" => leaderboard.id)
    end

    it "enqueues score recalculation when from_date moves earlier" do
      leaderboard =
        Fabricate(
          :gamification_leaderboard,
          created_by_id: admin.id,
          from_date: 10.days.ago.to_date,
        )

      put "/admin/plugins/gamification/leaderboard/#{leaderboard.id}.json",
          params: {
            name: leaderboard.name,
            from_date: 30.days.ago.to_date,
          }

      expect(response.status).to eq(200)
      expect(Jobs::RecalculateLeaderboardScores.jobs.size).to eq(1)
      expect(Jobs::RefreshLeaderboardPositions.jobs.size).to eq(0)

      job_data = Jobs::RecalculateLeaderboardScores.jobs.first["args"].first
      expect(job_data).to include("leaderboard_id" => leaderboard.id)
    end

    it "enqueues score recalculation when from_date is cleared" do
      leaderboard =
        Fabricate(
          :gamification_leaderboard,
          created_by_id: admin.id,
          from_date: 10.days.ago.to_date,
        )

      put "/admin/plugins/gamification/leaderboard/#{leaderboard.id}.json",
          params: {
            name: leaderboard.name,
            from_date: nil,
          }

      expect(response.status).to eq(200)
      expect(Jobs::RecalculateLeaderboardScores.jobs.size).to eq(1)
      expect(Jobs::RefreshLeaderboardPositions.jobs.size).to eq(0)

      job_data = Jobs::RecalculateLeaderboardScores.jobs.first["args"].first
      expect(job_data).to include("leaderboard_id" => leaderboard.id)
    end

    it "enqueues positions refresh when from_date moves later" do
      leaderboard =
        Fabricate(
          :gamification_leaderboard,
          created_by_id: admin.id,
          from_date: 30.days.ago.to_date,
        )

      put "/admin/plugins/gamification/leaderboard/#{leaderboard.id}.json",
          params: {
            name: leaderboard.name,
            from_date: 10.days.ago.to_date,
          }

      expect(response.status).to eq(200)
      expect(Jobs::RefreshLeaderboardPositions.jobs.size).to eq(1)
      expect(Jobs::RecalculateLeaderboardScores.jobs.size).to eq(0)

      job_data = Jobs::RefreshLeaderboardPositions.jobs.first["args"].first
      expect(job_data).to include("leaderboard_id" => leaderboard.id)
    end
  end

  describe "#show" do
    # parity: plugin-gamification.leaderboards.show.json
    it "returns admin-only scoring configuration" do
      scorable_category_id = 123
      leaderboard =
        Fabricate(
          :gamification_leaderboard,
          created_by_id: admin.id,
          score_overrides: {
            "like_received" => 10,
          },
          scorable_category_ids: [scorable_category_id],
        )

      get "/admin/plugins/discourse-gamification/leaderboards/#{leaderboard.id}.json"

      expect(response.status).to eq(200)
      expect(response.parsed_body["leaderboard"]).to include(
        "score_overrides" => {
          "like_received" => 10,
        },
        "scorable_category_ids" => [scorable_category_id],
      )
    end
  end

  describe "destroy" do
    # parity: plugin-gamification.leaderboards.delete.json
    it "deletes leaderboard and enqueues deletion of positions" do
      leaderboard = Fabricate(:gamification_leaderboard, created_by_id: admin.id)

      delete "/admin/plugins/gamification/leaderboard/#{leaderboard.id}.json"

      expect { leaderboard.reload }.to raise_error(ActiveRecord::RecordNotFound)

      job_data = Jobs::DeleteLeaderboardPositions.jobs.first["args"].first
      expect(job_data).to include("leaderboard_id" => leaderboard.id)
    end
  end

  describe "#recalculate_scores" do
    # parity: plugin-gamification.leaderboards.recalculate-scores
    it "enqueues the job with 'since' date" do
      put "/admin/plugins/gamification/recalculate-scores.json", params: { from_date: 10.days.ago }
      expect(response.status).to eq(200)
      expect(Jobs::RecalculateScores.jobs.size).to eq(1)

      job_data = Jobs::RecalculateScores.jobs.first["args"].first
      expect(Date.parse(job_data["since"])).to eq(10.days.ago.midnight)
    end

    # parity: plugin-gamification.leaderboards.recalculate-scores.invalid-date
    it "does not enqueue the job with invalid 'since' date" do
      put "/admin/plugins/gamification/recalculate-scores.json",
          params: {
            from_date: 1.day.from_now,
          }
      expect(response.status).to eq(400)
      expect(Jobs::RecalculateScores.jobs.size).to eq(0)
    end
  end

  describe "access" do
    # parity: plugin-gamification.access.moderator
    it "denies moderators" do
      sign_in(Fabricate(:moderator))
      get "/admin/plugins/discourse-gamification/leaderboards.json"
      expect(response.status).to eq(403)
    end

    # parity: plugin-gamification.access.anon
    it "is not found for anonymous users" do
      reset!
      get "/admin/plugins/discourse-gamification/leaderboards.json"
      expect(response.status).to eq(404)
    end
  end
end
