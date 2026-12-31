# frozen_string_literal: true

RSpec.describe FreedomPatches::ActionDispatchJourneyRouter, type: :request do
  it "recognizes normal deep secure upload paths preserving the full path and filename" do
    nested_path = "site/original/3X/a/b/photo.large.jpg"

    expect(Rails.application.routes.recognize_path("/secure-uploads/#{nested_path}")).to eq(
      controller: "uploads",
      action: "show_secure",
      path: nested_path,
    )
    expect(Rails.application.routes.recognize_path("/secure-media-uploads/#{nested_path}")).to eq(
      controller: "uploads",
      action: "_show_secure_deprecated",
      path: nested_path,
    )
  end

  it "skips Journey's simulator for paths exceeding the separator limit" do
    Rails.application.routes.routes.simulator.expects(:memos).never

    expect {
      Rails.application.routes.recognize_path("/secure-uploads/#{"a/" * 70}photo.jpg")
    }.to raise_error(ActionController::RoutingError)
  end

  it "serves 404 over HTTP once a path exceeds the separator limit" do
    setup_s3
    SiteSetting.secure_uploads = true
    sign_in(Fabricate(:user))
    upload = Fabricate(:upload_s3)

    get "/secure-uploads/#{"a/" * 61}#{upload.sha1}.png"
    expect(response.status).to eq(302)

    get "/secure-uploads/#{"a/" * 62}#{upload.sha1}.png"
    expect(response.status).to eq(404)
  end

  it "bounds dense invalid UTF-8 paths without raising from separator counting" do
    route_set = ActionDispatch::Routing::RouteSet.new
    route_set.draw { get "/foo/*path" => "foo#show" }

    sparse_invalid_path = "/bar/#{"a" * 70}\xFF".dup.force_encoding("UTF-8")
    sparse_request =
      ActionDispatch::Request.new("PATH_INFO" => sparse_invalid_path, "REQUEST_METHOD" => "GET")
    matched = false
    route_set.router.recognize(sparse_request) { matched = true }
    expect(matched).to eq(false)

    dense_invalid_path = "/foo/#{"a/" * 70}\xFF".dup.force_encoding("UTF-8")
    dense_request =
      ActionDispatch::Request.new("PATH_INFO" => dense_invalid_path, "REQUEST_METHOD" => "GET")
    route_set.routes.simulator.expects(:memos).never
    route_set.router.recognize(dense_request) { matched = true }
    expect(matched).to eq(false)
  end
end
