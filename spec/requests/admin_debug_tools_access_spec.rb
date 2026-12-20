# frozen_string_literal: true

RSpec.describe "Debug tools access" do
  fab!(:admin)
  fab!(:moderator)

  # parity: developer.debug.error-logs.admin-only
  it "serves Logster at /logs to admins only" do
    get "/logs"
    expect(response.status).to eq(404)

    sign_in(moderator)
    get "/logs"
    expect(response.status).to eq(404)

    sign_in(admin)
    get "/logs"
    expect(response.status).to eq(200)
  end

  # parity: developer.debug.background-jobs.admin-only
  it "serves Sidekiq at /sidekiq to admins only" do
    get "/sidekiq"
    expect(response.status).to eq(404)

    sign_in(moderator)
    get "/sidekiq"
    expect(response.status).to eq(404)

    sign_in(admin)
    get "/sidekiq"
    expect(response.status).to eq(200)
  end

  # parity: developer.debug.safe-mode.page
  it "serves the safe mode page to everyone while safe mode is enabled" do
    get "/safe-mode"
    expect(response.status).to eq(200)
  end
end
