# frozen_string_literal: true

RSpec.describe AssignedGroupSerializer do
  it "includes the group's avatar metadata" do
    group = Fabricate(:group, flair_icon: "star", flair_bg_color: "ffffff", flair_color: "000000")

    json = described_class.new(group, root: false).as_json

    expect(json).to include(
      id: group.id,
      name: group.name,
      flair_url: "star",
      flair_bg_color: "ffffff",
      flair_color: "000000",
    )
  end

  it "includes the name of automatic groups without an avatar" do
    group = Group[:staff]

    json = described_class.new(group, root: false).as_json

    expect(json[:name]).to eq(group.name)
    expect(json[:flair_url]).to be_nil
  end

  it "includes an uploaded group avatar" do
    group = Fabricate(:group, flair_upload: Fabricate(:upload))
    assignment = Fabricate(:topic_assignment, assigned_to: group)
    loaded_assignment = Assignment.strict_loading.includes(:assigned_to).find(assignment.id)

    json = described_class.new(loaded_assignment.assigned_to, root: false).as_json

    expect(json[:flair_url]).to eq(group.flair_url)
  end
end
