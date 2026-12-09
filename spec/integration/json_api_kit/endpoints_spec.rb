# frozen_string_literal: true

RSpec.describe "Routed JSON:API Kit endpoints" do
  subject(:endpoints) { JsonApiKit::Endpoints.from_routes }

  it "discovers the core group endpoint" do
    expect(endpoints).to include(
      JsonApiKit::Endpoint.new(
        path: JsonApiKit::Endpoint::Path.new("/api/groups/:id"),
        http_method: JsonApiKit::HttpMethod::GET,
        controller: Api::GroupsController,
        action_name: "show",
        operation: JsonApiKit::Operation::Individual.new(resource: GroupResource),
      ),
    )
  end
end
