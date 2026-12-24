# frozen_string_literal: true

RSpec.describe "Score event API key scope" do
  fab!(:admin)
  let(:api_key) { Fabricate(:api_key, user: admin) }
  let!(:api_key_scope) do
    Fabricate(
      :api_key_scope,
      api_key_id: api_key.id,
      resource: "gamification",
      action: "create_score_events",
    )
  end

  let(:headers) { { "Api-Key" => api_key.key } }

  before { SiteSetting.discourse_gamification_enabled = true }

  it "rejects unrelated admin operations with a create-only key" do
    put "/admin/plugins/gamification/recalculate-scores.json", headers: headers

    expect(response.status).to eq(404)

    get "/admin/users.json", headers: headers

    expect(response.status).to eq(404)
  end
end
