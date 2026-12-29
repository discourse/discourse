# frozen_string_literal: true

describe GroupsController do
  fab!(:allowed_group) { Fabricate(:group, name: "helpers") }
  fab!(:hidden_group) do
    Fabricate(
      :group,
      name: "layoff_committee",
      visibility_level: Group.visibility_levels[:owners],
      bio_raw: "Prepares the Lisbon office closure.",
    )
  end

  let(:api_key) { Fabricate(:api_key) }

  def api_headers
    { "Api-Key" => api_key.key, "Api-Username" => "system" }
  end

  it "denies the assigned tab for a key restricted to another group id" do
    ApiKeyScope.create!(
      api_key_id: api_key.id,
      resource: "groups",
      action: "administer_groups",
      allowed_parameters: {
        id: [allowed_group.id.to_s],
      },
    )

    get "/g/#{allowed_group.id}/assigned.json", headers: api_headers

    expect(response.status).to eq(403)
    expect(response.body).not_to include(hidden_group.name)
  end

  it "serves the assigned tab when the route type contains a dot" do
    get "/g/#{allowed_group.name}/assigned/john.doe"

    expect(response.status).to eq(200)
  end
end
