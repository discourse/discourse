# frozen_string_literal: true

describe EmailController do
  fab!(:user)

  let(:key) { UnsubscribeKey.create_key_for(user, "assignment") }

  before { SiteSetting.assign_enabled = true }

  it "lets users stop assignment emails, even when another option is invalid" do
    user.user_option.update_columns(timezone: "Invalid/Timezone")

    get "/email/unsubscribe/#{key}"
    expect(response.body).to include(I18n.t("unsubscribe.types.assignment"))

    post "/email/unsubscribe/#{key}", params: { unsubscribe_type: "1" }
    expect(user.user_option.reload).to have_attributes(
      email_level_when_assigned: "never",
      unsubscribed_from_all?: false,
    )
  end

  it "counts assignment emails as part of all emails" do
    user.user_option.unsubscribe_from_all!
    user.user_option.update!(email_level_when_assigned: nil)

    get "/email/unsubscribe/#{key}"
    expect(response.parsed_body.at_css("#unsubscribe_all")).to be_present

    post "/email/unsubscribe/#{key}", params: { unsubscribe_all: "1" }
    expect(user.user_option.reload.email_level_when_assigned).to eq("never")

    get "/email/unsubscribe/#{key}"
    expect(response.parsed_body.at_css("#unsubscribe_all")).to be_nil
  end
end
