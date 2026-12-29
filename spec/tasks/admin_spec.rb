# frozen_string_literal: true

describe "admin:create" do
  def run_with_env(env)
    previous = env.keys.index_with { |key| ENV[key] }
    env.each { |key, value| ENV[key] = value }
    capture_stdout { invoke_rake_task("admin:create") }
  ensure
    previous.each { |key, value| ENV[key] = value }
  end

  before { Rails.env.stubs(:development?).returns(true) }

  it "creates an active admin from env vars" do
    output =
      run_with_env(
        "ADMIN_EMAIL" => "new-admin@example.com",
        "ADMIN_USERNAME" => "new_admin",
        "ADMIN_PASSWORD" => "a-very-secure-password",
      )

    user = User.find_by_email("new-admin@example.com")
    expect(user).to have_attributes(username: "new_admin", admin: true, active: true)
    expect(user.confirm_password?("a-very-secure-password")).to eq(true)
    expect(user.trust_level).to be >= 1
    expect(output).to include("created with username new_admin")
  end

  it "suggests a username when ADMIN_USERNAME is missing" do
    run_with_env(
      "ADMIN_EMAIL" => "suggested@example.com",
      "ADMIN_PASSWORD" => "a-very-secure-password",
    )

    expect(User.find_by_email("suggested@example.com")).to have_attributes(
      username: be_present,
      admin: true,
    )
  end

  it "updates the password of an existing user and grants admin" do
    user = Fabricate(:user, email: "existing@example.com")

    run_with_env("ADMIN_EMAIL" => user.email, "ADMIN_PASSWORD" => "a-brand-new-password")

    user.reload
    expect(user.admin).to eq(true)
    expect(user.confirm_password?("a-brand-new-password")).to eq(true)
  end

  it "exits with the validation errors when the user is invalid" do
    expect {
      run_with_env("ADMIN_EMAIL" => "weak@example.com", "ADMIN_PASSWORD" => "short")
    }.to raise_error(SystemExit)

    expect(User.find_by_email("weak@example.com")).to be_nil
  end

  it "refuses to run outside development" do
    Rails.env.stubs(:development?).returns(false)

    expect {
      run_with_env(
        "ADMIN_EMAIL" => "prod@example.com",
        "ADMIN_PASSWORD" => "a-very-secure-password",
      )
    }.to raise_error(SystemExit)

    expect(User.find_by_email("prod@example.com")).to be_nil
  end
end
