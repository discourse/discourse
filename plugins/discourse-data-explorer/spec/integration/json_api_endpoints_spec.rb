# frozen_string_literal: true

RSpec.describe "Routed Data Explorer JSON:API endpoints" do
  subject(:endpoints) { JsonApiKit::Endpoints.from_routes }

  it "discovers plugin relationship routes declared through route defaults" do
    expect(endpoints).to include(
      JsonApiKit::Endpoint.new(
        path: JsonApiKit::Endpoint::Path.new("/api/data-explorer/queries/:id/cached-result"),
        http_method: JsonApiKit::HttpMethod::GET,
        controller: DiscourseDataExplorer::QueryRelatedResourcesController,
        action_name: "show",
        operation:
          JsonApiKit::Operation::RelatedResources.new(
            resource: DiscourseDataExplorer::QueryResource,
            relationship: DiscourseDataExplorer::QueryResource.relationship("cached_result"),
          ),
      ),
      JsonApiKit::Endpoint.new(
        path: JsonApiKit::Endpoint::Path.new("/api/data-explorer/queries/:id/groups"),
        http_method: JsonApiKit::HttpMethod::GET,
        controller: DiscourseDataExplorer::QueryRelatedResourcesController,
        action_name: "index",
        operation:
          JsonApiKit::Operation::RelatedResources.new(
            resource: DiscourseDataExplorer::QueryResource,
            relationship: DiscourseDataExplorer::QueryResource.relationship("groups"),
          ),
      ),
    )
  end
end
