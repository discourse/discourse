# frozen_string_literal: true

RSpec.describe ExportCsvController do
  describe "#export_entity" do
    fab!(:moderator)

    it "moderators can't export chat messages via the general csv export endpoint" do
      sign_in(moderator)
      post "/export_csv/export_entity.json", params: { entity: "chat_message" }
      expect(response).not_to be_successful
      expect(Jobs::ExportCsvFile.jobs.size).to eq(0)
    end
  end
end
