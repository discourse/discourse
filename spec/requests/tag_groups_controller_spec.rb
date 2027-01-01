# frozen_string_literal: true

RSpec.describe TagGroupsController do
  fab!(:user)

  describe "#index" do
    fab!(:tag_group)

    describe "for a non staff user" do
      # parity: tag-groups.access.non-staff
      it "is not accessible" do
        get "/tag_groups.json"

        expect(response.status).to eq(404)

        sign_in(user)
        get "/tag_groups.json"

        expect(response.status).to eq(404)
      end
    end

    describe "for a staff user" do
      fab!(:admin)

      before { sign_in(admin) }

      it "returns the expected response" do
        tag_group

        get "/tag_groups.json"

        expect(response.status).to eq(200)

        tag_groups = response.parsed_body["tag_groups"]

        expect(tag_groups.count).to eq(1)
        expect(tag_groups.first["id"]).to eq(tag_group.id)
      end
    end
  end

  describe "#search" do
    fab!(:tag)

    let(:everyone) { Group::AUTO_GROUPS[:everyone] }
    let(:staff) { Group::AUTO_GROUPS[:staff] }

    let(:full) { TagGroupPermission.permission_types[:full] }
    let(:readonly) { TagGroupPermission.permission_types[:readonly] }

    describe "when limit params is invalid" do
      include_examples "invalid limit params",
                       "/tag_groups/filter/search.json",
                       described_class::MAX_TAG_GROUPS_SEARCH_RESULTS
    end

    it "doesn't error when the max_tag_search_results setting is lowered from its default" do
      tag_group = tag_group_with_permission(everyone, readonly)

      SiteSetting.max_tag_search_results = 4

      get "/tag_groups/filter/search.json"
      expect(response.status).to eq(200)
      expect(response.parsed_body["results"].size).to eq(1)
      expect(response.parsed_body["results"].first["name"]).to eq(tag_group.name)
    end

    context "for anons" do
      it "returns the tag group with the associated tags" do
        tag_group = tag_group_with_permission(everyone, readonly)
        tag_group2 = tag_group_with_permission(everyone, readonly)

        get "/tag_groups/filter/search.json"
        expect(response.status).to eq(200)

        results = JSON.parse(response.body, symbolize_names: true).fetch(:results)

        expect(results).to contain_exactly(
          { name: tag_group.name, tags: [{ id: tag.id, name: tag.name, slug: tag.slug }] },
          { name: tag_group2.name, tags: [{ id: tag.id, name: tag.name, slug: tag.slug }] },
        )
      end

      it "returns an empty array if the tag group is private" do
        tag_group_with_permission(staff, full)

        get "/tag_groups/filter/search.json"
        expect(response.status).to eq(200)

        results = JSON.parse(response.body, symbolize_names: true).fetch(:results)

        expect(results).to be_empty
      end

      it "does not return the tags restricted to a category anons can't see" do
        tag_group = tag_group_with_permission(everyone, readonly)
        secret_tag = Fabricate(:tag)
        tag_group.tags << secret_tag
        CategoryTag.create!(
          category: Fabricate(:private_category, group: Fabricate(:group)),
          tag: secret_tag,
        )

        get "/tag_groups/filter/search.json"
        expect(response.status).to eq(200)

        results = JSON.parse(response.body, symbolize_names: true).fetch(:results)

        expect(results).to contain_exactly(
          { name: tag_group.name, tags: [{ id: tag.id, name: tag.name, slug: tag.slug }] },
        )
      end
    end

    context "for regular users" do
      before { sign_in(user) }

      it "returns the tag group" do
        tag_group = tag_group_with_permission(everyone, readonly)

        get "/tag_groups/filter/search.json"
        expect(response.status).to eq(200)

        results = JSON.parse(response.body, symbolize_names: true).fetch(:results)

        expect(results.first[:name]).to eq(tag_group.name)
      end

      it "returns an empty array if the tag group is private" do
        tag_group_with_permission(staff, full)

        get "/tag_groups/filter/search.json"
        expect(response.status).to eq(200)

        results = JSON.parse(response.body, symbolize_names: true).fetch(:results)

        expect(results).to be_empty
      end

      it "finds exact case-insensitive matches using the `names` param" do
        tag_group_with_permission(everyone, readonly, name: "Whee")
        tag_group_with_permission(everyone, readonly, name: "Whee Two")

        get "/tag_groups/filter/search.json", params: { names: ["WHEE"] }
        expect(response.status).to eq(200)

        results = JSON.parse(response.body, symbolize_names: true).fetch(:results)

        expect(results.count).to eq(1)
        expect(results.first[:name]).to eq("Whee")
      end

      it "finds partial matches using the `q` param" do
        tag_group_with_permission(everyone, readonly, name: "Whee")
        tag_group_with_permission(everyone, readonly, name: "Woop")
        tag_group_with_permission(everyone, readonly, name: "Hoop")

        get "/tag_groups/filter/search.json", params: { q: "oop" }
        expect(response.status).to eq(200)

        results = JSON.parse(response.body, symbolize_names: true).fetch(:results)

        expect(results.count).to eq(2)
        expect(results.first[:name]).to eq("Hoop")
        expect(results.last[:name]).to eq("Woop")
      end
    end

    def tag_group_with_permission(auto_group, permission_type, name: nil)
      options = { tags: [tag] }
      options.merge!({ name: name }) if name

      Fabricate(:tag_group, options).tap do |tag_group|
        tag_group.permissions = [[auto_group, permission_type]]
        tag_group.save!
      end
    end
  end

  describe "#create" do
    fab!(:admin)

    fab!(:tag1, :tag)
    fab!(:tag2, :tag)
    fab!(:parent_tag, :tag)

    before { sign_in(admin) }

    # parity: tag-groups.api.create
    it "creates a tag group and logs the creation" do
      post "/tag_groups.json",
           params: {
             tag_group: {
               name: "test_tag_group_log",
               tags: [
                 { id: tag1.id, name: tag1.name, slug: tag1.slug },
                 { id: tag2.id, name: tag2.name, slug: tag2.slug },
               ],
             },
           }

      expect(response.status).to eq(200)

      expect(TagGroup.last.id).to eq(response.parsed_body["tag_group"]["id"])

      expect(UserHistory.last).to have_attributes(
        acting_user_id: admin.id,
        action: UserHistory.actions[:tag_group_create],
        subject: "test_tag_group_log",
        new_value: response.parsed_body["tag_group"].to_json,
      )
    end

    it "creates a tag group with a parent tag" do
      post "/tag_groups.json",
           params: {
             tag_group: {
               name: "test_tag_group_with_parent",
               tag_names: [tag1.name],
               parent_tag_name: [parent_tag.name],
             },
           }

      expect(response.status).to eq(200)
      expect(response.parsed_body["tag_group"]["parent_tag"]).to eq(
        [{ "id" => parent_tag.id, "name" => parent_tag.name, "slug" => parent_tag.slug }],
      )
      expect(TagGroup.last.parent_tag).to eq(parent_tag)
    end

    it "creates a tag group with a mix of existing and brand-new tags" do
      post "/tag_groups.json",
           params: {
             tag_group: {
               name: "group_with_new_tags",
               tags: [{ id: tag1.id, name: tag1.name }, { name: "brand-new-tag" }],
             },
           }

      expect(response.status).to eq(200)

      created_group = TagGroup.find(response.parsed_body["tag_group"]["id"])
      new_tag = Tag.find_by(name: "brand-new-tag")

      expect(new_tag).to be_present
      expect(created_group.tags).to contain_exactly(tag1, new_tag)
    end

    it "creates a tag group with a brand-new parent tag" do
      post "/tag_groups.json",
           params: {
             tag_group: {
               name: "group_with_new_parent",
               tags: [{ id: tag1.id, name: tag1.name }],
               parent_tag: [{ name: "new-parent-tag" }],
             },
           }

      expect(response.status).to eq(200)

      created_group = TagGroup.find(response.parsed_body["tag_group"]["id"])
      new_parent = Tag.find_by(name: "new-parent-tag")

      expect(new_parent).to be_present
      expect(created_group.parent_tag).to eq(new_parent)
    end
  end

  describe "#delete" do
    fab!(:admin)

    fab!(:tag1, :tag)
    fab!(:tag2, :tag)
    fab!(:tag_group) { Fabricate(:tag_group, tags: [tag1, tag2]) }

    before { sign_in(admin) }

    # parity: tag-groups.api.delete
    it "deletes the tag group and logs the deletion" do
      previous_value = TagGroupSerializer.new(tag_group).to_json(root: false)

      delete "/tag_groups/#{tag_group.id}.json"

      expect(response.status).to eq(200)

      expect(TagGroup.find_by(id: tag_group.id)).to eq(nil)

      expect(UserHistory.last).to have_attributes(
        acting_user_id: admin.id,
        action: UserHistory.actions[:tag_group_destroy],
        subject: tag_group.name,
        previous_value:,
      )
    end
  end

  describe "#update" do
    fab!(:admin)

    fab!(:tag1, :tag)
    fab!(:tag2, :tag)
    fab!(:tag3, :tag)
    fab!(:parent_tag, :tag)
    fab!(:tag_group) { Fabricate(:tag_group, tags: [tag1, tag2]) }

    before { sign_in(admin) }

    # parity: tag-groups.api.update
    it "updates the tag group and logs the change" do
      previous_value = TagGroupSerializer.new(tag_group).to_json(root: false)

      put "/tag_groups/#{tag_group.id}.json",
          params: {
            tag_group: {
              name: "test_tag_group_new_name",
              tags: [
                { id: tag2.id, name: tag2.name, slug: tag2.slug },
                { id: tag3.id, name: tag3.name, slug: tag3.slug },
              ],
            },
          }

      expect(response.status).to eq(200)
      expect(tag_group.reload.tags.map(&:id)).to contain_exactly(tag2.id, tag3.id)

      expect(UserHistory.last).to have_attributes(
        acting_user_id: admin.id,
        action: UserHistory.actions[:tag_group_change],
        subject: "test_tag_group_new_name",
        previous_value:,
        new_value: response.parsed_body["tag_group"].to_json,
      )
    end

    it "ignores a conflicting body id and preserves the tag group's associations" do
      unused_id = Fabricate(:tag_group).tap(&:destroy!).id
      category = Fabricate(:category)
      category_tag_group = CategoryTagGroup.create!(category: category, tag_group: tag_group)
      required_tag_group =
        CategoryRequiredTagGroup.create!(category: category, tag_group: tag_group)
      permission = tag_group.tag_group_permissions.sole
      memberships = tag_group.tag_group_memberships.to_a

      put "/tag_groups/#{tag_group.id}.json",
          params: {
            tag_group: {
              id: unused_id,
              name: "updated_name",
              tags: [{ id: tag1.id }, { id: tag2.id }],
            },
          },
          as: :json

      expect(response.status).to eq(200)
      expect(response.parsed_body["tag_group"]["id"]).to eq(tag_group.id)
      expect(tag_group.reload.name).to eq("updated_name")
      expect(TagGroup.exists?(unused_id)).to eq(false)
      expect(tag_group.tags).to contain_exactly(tag1, tag2)
      expect(tag_group.tag_group_permissions.reload).to contain_exactly(permission)
      expect(tag_group.tag_group_memberships.reload).to contain_exactly(*memberships)
      expect(category_tag_group.reload.tag_group).to eq(tag_group)
      expect(required_tag_group.reload.tag_group).to eq(tag_group)
    end

    it "updates the tag group's parent tag" do
      put "/tag_groups/#{tag_group.id}.json",
          params: {
            tag_group: {
              parent_tag_name: [parent_tag.name],
            },
          }

      expect(response.status).to eq(200)
      expect(response.parsed_body["tag_group"]["parent_tag"]).to eq(
        [{ "id" => parent_tag.id, "name" => parent_tag.name, "slug" => parent_tag.slug }],
      )
      expect(tag_group.reload.parent_tag).to eq(parent_tag)
    end

    it "adds a brand-new tag to an existing tag group" do
      put "/tag_groups/#{tag_group.id}.json",
          params: {
            tag_group: {
              tags: [{ id: tag1.id, name: tag1.name }, { name: "another-new-tag" }],
            },
          }

      expect(response.status).to eq(200)

      new_tag = Tag.find_by(name: "another-new-tag")

      expect(new_tag).to be_present
      expect(tag_group.reload.tags).to contain_exactly(tag1, new_tag)
    end

    it "updates a tag group with a brand-new parent tag" do
      put "/tag_groups/#{tag_group.id}.json",
          params: {
            tag_group: {
              parent_tag: [{ name: "new-update-parent" }],
            },
          }

      expect(response.status).to eq(200)

      new_parent = Tag.find_by(name: "new-update-parent")

      expect(new_parent).to be_present
      expect(tag_group.reload.parent_tag).to eq(new_parent)
    end

    it "returns an error when updating with a duplicate name" do
      Fabricate(:tag_group, name: "existing_name")
      original_name = tag_group.name

      put "/tag_groups/#{tag_group.id}.json", params: { tag_group: { name: "existing_name" } }

      expect(response.status).to eq(422)
      expect(tag_group.reload.name).to eq(original_name)
    end

    it "rejects empty permissions on an existing tag group" do
      group = Fabricate(:group)
      tag_group.permissions = { group.id => TagGroupPermission.permission_types[:full] }
      tag_group.save!

      put "/tag_groups/#{tag_group.id}.json",
          params: {
            tag_group: {
              tags: [{ id: tag1.id, name: tag1.name }],
              permissions: {
              },
            },
          },
          as: :json

      expect(response.status).to eq(422)

      tag_group.reload
      permissions = tag_group.tag_group_permissions.pluck(:group_id, :permission_type).to_h
      expect(permissions).to eq(group.id => TagGroupPermission.permission_types[:full])
    end

    it "does not create a staff action log entry when update fails" do
      Fabricate(:tag_group, name: "existing_name")

      expect {
        put "/tag_groups/#{tag_group.id}.json", params: { tag_group: { name: "existing_name" } }
      }.not_to change { UserHistory.where(action: UserHistory.actions[:tag_group_change]).count }
    end
  end

  it "creates all requested member tags regardless of the per-topic tag limit" do
    sign_in(Fabricate(:admin))
    SiteSetting.max_tags_per_topic = 2
    names = %w[first second third]
    post "/tag_groups.json",
         params: {
           tag_group: {
             name: "Many tags",
             tags: names.map { |name| { name: } },
           },
         }
    expect(response.status).to eq(200)
    expect(TagGroup.find_by!(name: "Many tags").tags.pluck(:name)).to contain_exactly(*names)
  end
end
