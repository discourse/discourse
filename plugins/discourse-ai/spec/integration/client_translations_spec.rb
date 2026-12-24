# frozen_string_literal: true

RSpec.describe "Client translations" do
  it "keeps secrets.modal and concepts keys under their expected scopes" do
    expect(I18n.t("js.discourse_ai.secrets.modal.title")).to eq("Create new credential")
    expect(I18n.t("js.discourse_ai.concepts.short_title")).to eq("Concepts")
  end
end
