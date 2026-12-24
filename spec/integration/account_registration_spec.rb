# frozen_string_literal: true

RSpec.describe "Account registration" do
  let(:server_session) { request.server_session }

  it "handles the honeypot and challenge fields" do
    get "/session/hp.json"
    expect(response.status).to eq(200)

    json = response.parsed_body

    params = {
      email: "jane@jane.com",
      name: "jane",
      username: "jane",
      password_confirmation: json["value"],
      challenge: json["challenge"].reverse,
      password: SecureRandom.hex,
    }

    expect(server_session[UsersController::HONEYPOT_KEY]).to eq(json["value"])
    expect(server_session[UsersController::CHALLENGE_KEY]).to eq(json["challenge"])

    post "/u.json", params: params

    expect(response.status).to eq(200)

    jane = User.find_by(username: "jane")

    expect(jane.email).to eq("jane@jane.com")

    expect(server_session[UsersController::HONEYPOT_KEY]).to eq(nil)
    expect(server_session[UsersController::CHALLENGE_KEY]).to eq(nil)
  end
end
