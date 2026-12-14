# frozen_string_literal: true

RSpec.describe "Rejecting Rails multiparameter parameters" do
  fab!(:user)

  let(:valid_draft_fields) do
    { draft_key: "multiparam_test", sequence: 0, data: { reply: "valid draft payload" }.to_json }
  end

  before { sign_in(user) }

  it "allows normal requests without multiparameter keys" do
    post "/drafts.json",
         params: valid_draft_fields.to_json,
         headers: {
           "CONTENT_TYPE" => "application/json",
         }

    expect(response.status).to eq(200)
  end

  it "rejects JSON requests containing a multiparameter key" do
    payload = valid_draft_fields.merge("field(1i)" => "1").to_json

    post "/drafts.json", params: payload, headers: { "CONTENT_TYPE" => "application/json" }

    expect(response.status).to eq(400)
  end

  it "rejects nested multiparameter keys inside JSON objects and arrays" do
    payload = valid_draft_fields.merge("nested" => [{ "field(2f)" => "1" }]).to_json

    post "/drafts.json", params: payload, headers: { "CONTENT_TYPE" => "application/json" }

    expect(response.status).to eq(400)
  end

  it "rejects URL-encoded form requests containing a multiparameter key" do
    form_body = URI.encode_www_form(valid_draft_fields.to_a + [%w[field(1i) 1]])

    post "/drafts.json",
         params: form_body,
         headers: {
           "CONTENT_TYPE" => "application/x-www-form-urlencoded",
         }

    expect(response.status).to eq(400)
  end

  it "rejects multipart form requests containing a multiparameter key" do
    boundary = "----MultipartMultiparam"
    fields = valid_draft_fields.to_a + [%w[field(1i) 1]]
    body =
      fields
        .map do |name, value|
          "--#{boundary}\r\nContent-Disposition: form-data; name=\"#{name}\"\r\n\r\n#{value}\r\n"
        end
        .join + "--#{boundary}--\r\n"

    post "/drafts.json",
         params: body,
         headers: {
           "CONTENT_TYPE" => "multipart/form-data; boundary=#{boundary}",
         }

    expect(response.status).to eq(400)
  end

  it "rejects query strings containing a multiparameter key" do
    get "/latest.json?field(1)=1"

    expect(response.status).to eq(400)
  end

  it "rejects multiparameter keys on ActionController::Base controllers such as WebhooksController" do
    SiteSetting.mandrill_authentication_key = "mandrill-secret"
    form_body = URI.encode_www_form([["mandrill_events(1i)", "[]"]])

    post "/webhooks/mandrill.json",
         params: form_body,
         headers: {
           "CONTENT_TYPE" => "application/x-www-form-urlencoded",
         }

    expect(response.status).to eq(400)
  end
end
