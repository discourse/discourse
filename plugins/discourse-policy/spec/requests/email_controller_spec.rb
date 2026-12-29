# frozen_string_literal: true

describe EmailController do
  fab!(:user)

  before { enable_current_plugin }

  it "lets users stop policy emails" do
    user.user_option.update!(policy_email_frequency: "always")
    key = UnsubscribeKey.create_key_for(user, "policy_email")

    get "/email/unsubscribe/#{key}"
    expect(response.body).to include(I18n.t("unsubscribe.types.policy_email"))

    post "/email/unsubscribe/#{key}", params: { unsubscribe_type: "1" }
    expect(user.user_option.reload.policy_email_frequency).to eq("never")
  end
end
