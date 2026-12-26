# frozen_string_literal: true

describe "Old AI settings URL" do
  fab!(:admin)

  before do
    enable_current_plugin
    sign_in(admin)
  end

  after { AdminRedirects.reset! }

  it "lists AI's settings in All settings" do
    get "/admin/plugins/discourse-ai/settings"

    expect(response).to redirect_permanently_to("/admin/all-settings?filter=plugin%3Adiscourse-ai")
  end

  it "keeps a filter the link names" do
    get "/admin/plugins/discourse-ai/settings?filter=ai_image_caption_agent"

    expect(response).to redirect_permanently_to("/admin/all-settings?filter=ai_image_caption_agent")
  end
end
