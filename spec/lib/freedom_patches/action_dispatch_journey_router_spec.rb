# frozen_string_literal: true

RSpec.describe FreedomPatches::ActionDispatchJourneyRouter, type: :request do
  it "recognizes normal deep cdn_asset paths preserving the full path and filename" do
    nested_path = "site/original/3X/a/b/photo.large.jpg"

    expect(Rails.application.routes.recognize_path("/cdn_asset/default/#{nested_path}")).to eq(
      controller: "static",
      action: "cdn_asset",
      site: "default",
      path: nested_path,
    )
  end

  it "skips Journey's simulator for paths exceeding the separator limit" do
    Rails.application.routes.routes.simulator.expects(:memos).never

    expect {
      Rails.application.routes.recognize_path("/cdn_asset/default/#{"a/" * 70}photo.jpg")
    }.to raise_error(ActionController::RoutingError)
  end

  it "serves 404 over HTTP once a path exceeds the separator limit" do
    site = RailsMultisite::ConnectionManagement.current_db
    assets_path = Rails.public_path.join("assets")
    FileUtils.mkdir_p(assets_path)
    file_64 = assets_path.join("#{"a." * 61}js")
    file_65 = assets_path.join("#{"a." * 62}js")
    File.write(file_64, "ok")
    File.write(file_65, "ok")

    get "/cdn_asset/#{site}/#{file_64.basename}"
    expect(response.status).to eq(200)

    get "/cdn_asset/#{site}/#{file_65.basename}"
    expect(response.status).to eq(404)
  ensure
    File.delete(file_64) if file_64 && File.exist?(file_64)
    File.delete(file_65) if file_65 && File.exist?(file_65)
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
