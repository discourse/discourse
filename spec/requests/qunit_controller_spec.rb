# frozen_string_literal: true

RSpec.describe QunitController do
  def production_sign_in(user)
    # We need to call sign_in before stubbing the method because SessionController#become
    # checks for the current env when the file is loaded.
    # We need to make sure become is called once before stubbing, or the method
    # wont'be available for future tests if this one runs first.
    sign_in(user) if user
    Rails.env.stubs(:production?).returns(true)
  end

  it "hides page for regular users in production" do
    production_sign_in(Fabricate(:user))
    get "/theme-qunit"
    expect(response.status).to eq(404)
  end

  it "hides page for anon in production" do
    production_sign_in(nil)
    get "/theme-qunit"
    expect(response.status).to eq(404)
  end

  it "shows page for admin in production" do
    production_sign_in(Fabricate(:admin))
    get "/theme-qunit"
    expect(response.status).to eq(200)
  end

  describe "#core" do
    it "redirects the theme-qunit target to the theme tests page" do
      get "/tests", params: { target: "theme-qunit" }
      expect(response).to redirect_to("/theme-qunit")
    end

    it "returns 404 for an unknown target" do
      get "/tests", params: { target: "missing-plugin" }
      expect(response.status).to eq(404)
    end

    it "omits the live reload iframe when running under testem" do
      EmberAssets.stubs(:has_tests?).returns(true)
      EmberAssets.stubs(:import_map).returns({})
      EmberAssets.stubs(:script_chunks).returns(
        {
          "test-support" => ["test-support"],
          "test-entrypoint" => ["test-entrypoint"],
          "qunit-live-reload" => ["qunit-live-reload"],
        },
      )

      get "/tests"
      expect(response.status).to eq(200)
      expect(response.body).to include("qunit-live-reload")

      get "/tests", params: { testem: "1" }
      expect(response.status).to eq(200)
      expect(response.body).not_to include("qunit-live-reload")
    end
  end
end
