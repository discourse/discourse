# frozen_string_literal: true

describe Patreon::PatreonAdminController do
  describe "#list" do
    let(:group1) { Fabricate(:group) }
    let(:group2) { Fabricate(:group) }
    let(:admin) { Fabricate(:admin) }
    let(:filters) { { group1.id.to_s => ["0"], group2.id.to_s => ["208"], "777" => ["888"] } }
    let(:rewards) { { "1": { sample: "reward" }, "2": { another: "one" } } }

    before do
      sign_in(admin)
      SiteSetting.patreon_enabled = true
      SiteSetting.patreon_creator_access_token = "TOKEN"
      SiteSetting.patreon_creator_refresh_token = "TOKEN"
      Patreon.set("filters", filters)
      Patreon.set("rewards", rewards)
    end

    # parity: plugin-patreon.filters.list.json
    it "returns the Patreon groups" do
      get "/patreon/list.json"

      result = JSON.parse(response.body)
      expect(result["filters"].count).to eq(2)
      expect(result["rewards"].count).to eq(2)
    end

    # parity: plugin-patreon.filters.unconfigured.json
    it "reports that it is unconfigured when the creator tokens are missing" do
      SiteSetting.patreon_creator_access_token = ""

      get "/patreon/list.json"

      expect(response.status).to eq(200)
      expect(response.parsed_body).to eq("unconfigured" => true)
    end

    it "returns the Patreon rewards" do
      get "/patreon/rewards.json"

      rewards = JSON.parse(response.body)
      expect(rewards.count).to eq(2)
    end

    # parity: plugin-patreon.filters.edit
    it "updates an existing filter" do
      ids = %w[1 2]

      post "/patreon/list.json", params: { rewards_ids: ids, group_id: group1.id }

      expect(Patreon.get("filters")[group1.id.to_s]).to eq(ids)
    end

    # parity: plugin-patreon.filters.delete.json
    it "deletes a filter" do
      expect { delete "/patreon/list.json", params: { group_id: group1.id } }.to change {
        Patreon.get("filters").count
      }.by(-1)
      expect(Patreon.get("filters")[group1.id.to_s]).to eq(nil)
    end

    it "synchronizes Patreon groups" do
      Patreon::Patron.expects(:sync_groups)
      post "/patreon/sync_groups.json"
    end

    # parity: plugin-patreon.filters.update-data.job
    it "enqueues the patron and group synchronization job" do
      expect_enqueued_with(job: :patreon_sync_patrons_to_groups) do
        post "/patreon/update_data.json"
      end

      expect(response.status).to eq(200)
    end
  end

  describe "#email" do
    fab!(:admin)
    fab!(:moderator)
    fab!(:patron) do
      Fabricate(:user).tap do |u|
        u.custom_fields["patreon_id"] = "111"
        u.save_custom_fields
      end
    end

    before do
      SiteSetting.patreon_enabled = true
      SiteSetting.patreon_creator_access_token = "TOKEN"
      SiteSetting.patreon_creator_refresh_token = "TOKEN"
      Patreon.set("users", { "111" => "patron@example.com" })
    end

    # parity: plugin-patreon.user.email
    it "shows an admin a patron's Patreon email and logs the check" do
      sign_in(admin)

      get "/u/#{patron.username}/patreon_email.json", params: { context: "profile" }

      expect(response.status).to eq(200)
      expect(response.parsed_body["email"]).to eq("patron@example.com")
      expect(UserHistory.where(action: UserHistory.actions[:check_email]).count).to eq(1)
    end

    # parity: plugin-patreon.user.email.access
    it "returns 403 for a moderator" do
      sign_in(moderator)

      get "/u/#{patron.username}/patreon_email.json"

      expect(response.status).to eq(403)
      expect(response.parsed_body).not_to have_key("email")
    end
  end
end
