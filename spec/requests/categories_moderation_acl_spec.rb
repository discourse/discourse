# frozen_string_literal: true

RSpec.describe CategoriesController do
  describe "#update_moderation_acl" do
    fab!(:admin)
    fab!(:moderator)
    fab!(:user)
    fab!(:group)
    fab!(:category)

    let(:acl) do
      [
        { type: "group", id: group.id, permission: "moderate" },
        { type: "user", id: user.id, permission: "manage_private_spaces" },
      ]
    end

    def put_acl(extra = {})
      put "/category/#{category.id}/moderation_acl.json", params: { acl: }.merge(extra)
    end

    it "requires login" do
      put_acl

      expect(response.status).to eq(403)
    end

    context "when signed in as a moderator" do
      before { sign_in(moderator) }

      it "is forbidden and writes nothing" do
        expect { put_acl }.not_to change { AccessControlList.count }

        expect(response.status).to eq(403)
      end
    end

    context "when signed in as an admin" do
      before { sign_in(admin) }

      it "replaces the category moderation ACL and seeds the system owner" do
        put_acl

        expect(response.status).to eq(200)
        acl = category.reload.permission_acl
        expect(acl.permission_group_ids("moderate")).to eq([group.id])
        expect(acl.permission_user_ids("manage_private_spaces")).to include(user.id)
        expect(acl.permission_user_ids(Acl::Permissions::OWNER)).to eq([Discourse::SYSTEM_USER_ID])
      end

      it "rejects owner changes" do
        put_acl(owner_user_ids: [user.id])

        expect(response.status).to eq(400)
        expect(AccessControlList.where(target: category)).to be_empty
      end

      it "rejects owner grants submitted as ACL entries" do
        put "/category/#{category.id}/moderation_acl.json",
            params: {
              acl: [{ type: "user", id: user.id, permission: "owner" }],
            }

        expect(response.status).to eq(422)
        expect(AccessControlList.where(target: category)).to be_empty
      end

      it "returns 404 for a missing category" do
        put "/category/-999/moderation_acl.json", params: { acl: }

        expect(response.status).to eq(404)
      end

      it "clears grants when no entries are sent while keeping the owner" do
        put_acl
        put "/category/#{category.id}/moderation_acl.json"

        expect(response.status).to eq(200)
        acl = category.reload.permission_acl
        expect(acl.permission_group_ids("moderate")).to be_empty
        expect(acl.permission_user_ids(Acl::Permissions::OWNER)).to eq([Discourse::SYSTEM_USER_ID])
      end
    end
  end

  describe "ordinary category writes" do
    fab!(:admin)
    fab!(:user)
    fab!(:category)

    before { sign_in(admin) }

    it "cannot change the category ACL owner" do
      Categories::UpdateModerationAcl.call(
        params: {
          category_id: category.id,
          acl_entries: [],
        },
        guardian: admin.guardian,
      )

      put "/categories/#{category.id}.json",
          params: {
            name: "Renamed synthetic category",
            owner_user_ids: [user.id],
            acl: [{ type: "user", id: user.id, permission: "moderate" }],
          }

      expect(response.status).to eq(200)
      acl = category.reload.permission_acl
      expect(acl.permission_user_ids(Acl::Permissions::OWNER)).to eq([Discourse::SYSTEM_USER_ID])
      expect(acl.permission_user_ids("moderate")).to eq([Discourse::SYSTEM_USER_ID])
    end
  end
end
