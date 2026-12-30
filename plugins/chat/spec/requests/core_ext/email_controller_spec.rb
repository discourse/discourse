# frozen_string_literal: true

describe EmailController do
  fab!(:user)

  before { SiteSetting.chat_enabled = true }

  it "lets users stop chat summaries" do
    user.user_option.send_chat_email_when_away!
    key = UnsubscribeKey.create_key_for(user, "chat_summary")

    get "/email/unsubscribe/#{key}"
    expect(response.body).to include(I18n.t("unsubscribe.types.chat_summary"))

    post "/email/unsubscribe/#{key}", params: { unsubscribe_type: "1" }
    expect(user.user_option.reload.chat_email_frequency).to eq("never")
  end
end
