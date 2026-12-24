# frozen_string_literal: true

RSpec.describe "Decision model access" do
  fab!(:admin)
  fab!(:ai_secret)

  let(:valid_attrs) do
    {
      display_name: "Jev",
      name: "jev-latest",
      provider: "system_one",
      url: "https://api.typesafe.ai/v1/systemone",
      ai_secret_id: ai_secret.id,
      vision_enabled: false,
      custom_headers: [{ "name" => "X-Custom-Key", "value" => "sensitive-header-value" }],
    }
  end

  before do
    enable_current_plugin
    sign_in(admin)
  end

  describe "seeded decision models" do
    fab!(:seeded_model) do
      Fabricate(
        :decision_model,
        id: -1,
        ai_secret: nil,
        api_key: "seeded-key",
        url: "https://jolteon.internal/v1/systemone",
        custom_headers: [{ "name" => "X-Pool", "value" => "internal-pool" }],
      )
    end

    it "cannot be updated or deleted" do
      put "/admin/plugins/discourse-ai/ai-decision-models/#{seeded_model.id}.json",
          params: {
            ai_decision_model: valid_attrs,
          }
      expect(response.status).to eq(403)

      delete "/admin/plugins/discourse-ai/ai-decision-models/#{seeded_model.id}.json"
      expect(response.status).to eq(403)

      expect(seeded_model.reload).to have_attributes(
        display_name: "TypeSafe Jev",
        url: "https://jolteon.internal/v1/systemone",
      )
    end
  end

  describe "authorization" do
    fab!(:decision_model)

    it "restricts every action to administrators" do
      sign_in(Fabricate(:moderator))
      base_path = "/admin/plugins/discourse-ai/ai-decision-models"
      [
        [:get, ""],
        [:get, "/new"],
        [:get, "/#{decision_model.id}/edit"],
        [:post, ""],
        [:put, "/#{decision_model.id}"],
        [:delete, "/#{decision_model.id}"],
        [:post, "/test"],
      ].each do |method, path|
        public_send(method, "#{base_path}#{path}.json", params: { ai_decision_model: valid_attrs })
        expect(response.status).to eq(404)
      end
      expect(decision_model.reload.display_name).to eq("TypeSafe Jev")
      expect(DecisionModel.count).to eq(1)
      expect(AiApiAuditLog.count).to eq(0)
    end
  end
end
