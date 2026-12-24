# frozen_string_literal: true

RSpec.describe "Search term limit" do
  it "rejects oversized search text in full-page and header searches" do
    term = (1..51).map { |number| "word#{number}" }.join(" ")

    get "/search.json", params: { q: term }
    expect(response.status).to eq(400)

    get "/search/query.json", params: { term: term }
    expect(response.status).to eq(400)
  end
end
