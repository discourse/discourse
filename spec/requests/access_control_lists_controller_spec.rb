# frozen_string_literal: true

RSpec.describe AccessControlListsController do
  fab!(:current_user, :user)

  class EvaluateModificationRequestTestTarget < ActiveRecord::Base
    include AclTarget

    self.table_name = "posts"

    ACL_PERMISSIONS = Acl::Permissions.new(:view, :edit, :manage)

    def self.acl_target_key
      "evaluate_modification_request_test_target"
    end

    def self.loss_warning_permissions
      ["manage"]
    end
  end

  describe "#search_grantees" do
    before { sign_in(current_user) }

    it "returns matching users and groups", :aggregate_failures do
      user = Fabricate(:user, username: "acl_search_user")
      group = Fabricate(:group, name: "acl_search_group", full_name: "ACL search group")

      get "/access-control/grantees/search.json", params: { term: "acl_search" }

      expect(response.status).to eq(200)
      expect(response.parsed_body["users"].map { |result| result["id"] }).to contain_exactly(
        user.id,
      )
      expect(response.parsed_body["groups"]).to contain_exactly(
        {
          "id" => group.id,
          "name" => group.name,
          "full_name" => group.full_name,
          "display_name" => group.full_name,
          "automatic" => false,
        },
      )
    end

    it "returns no results for a blank term", :aggregate_failures do
      get "/access-control/grantees/search.json", params: { term: "" }

      expect(response.status).to eq(200)
      expect(response.parsed_body).to eq({ "users" => [], "groups" => [] })
    end

    include_examples "invalid limit params",
                     "/access-control/grantees/search.json",
                     described_class::SEARCH_GRANTEES_LIMIT,
                     params: {
                       term: "acl_search",
                     }
  end

  context "when logged out" do
    it "requires login" do
      get "/access-control/grantees/search.json", params: { term: "acl_search" }

      expect(response.status).to eq(403)
    end
  end

  describe "#inherited" do
    class InheritedAclRequestTestTarget < ActiveRecord::Base
      include AclTarget

      self.table_name = "posts"
      ACL_PERMISSIONS = Acl::Permissions.new(:view)
    end

    fab!(:parent_post, :post)
    fab!(:child_post, :post)
    fab!(:group)
    fab!(:other_group, :group)
    fab!(:member, :user)

    let(:parent) { parent_post.becomes(InheritedAclRequestTestTarget) }
    let(:child) { child_post.becomes(InheritedAclRequestTestTarget) }
    let(:target_params) { { target_type: child.class.name, target_id: child.id } }

    before do
      sign_in(current_user)
      child_id = child.id
      parent_id = parent.id
      provider =
        Class.new do
          const_set(:PERMISSIONS, { "view" => "view" }.freeze)

          def self.child_model = InheritedAclRequestTestTarget

          def self.parent_model = InheritedAclRequestTestTarget

          define_singleton_method(:parent_pairs) do
            child_model.where(id: child_id).select("id AS child_id, #{parent_id} AS parent_id")
          end
        end
      DiscoursePluginRegistry.register_acl_parent_provider(
        provider,
        Struct.new(:enabled?).new(true),
      )
    end

    after { DiscoursePluginRegistry.reset_register!(:acl_parent_providers) }

    it "returns inherited grants and can filter them by user" do
      Fabricate(
        :access_control_list_with_users,
        target: child,
        permission: "owner",
        users: [current_user],
      )
      local_group = Fabricate(:group)
      AccessControlList.bulk_insert_flattened_acl!(
        [
          AccessControlList.flat_acl_for(group, "view", apply_to_children: true),
          AccessControlList.flat_acl_for(other_group, "view", apply_to_children: true),
          AccessControlList.flat_acl_for(local_group, "view"),
        ],
        parent,
        "core",
      )
      group.add(member)
      Guardian
        .any_instance
        .stubs(:can_see_inherited_acl_request_test_target?)
        .with(parent)
        .returns(true)

      get "/access-control/inherited.json", params: target_params

      expect(response.status).to eq(200)
      expect(response.parsed_body["inherited_acl"].pluck("id")).to contain_exactly(
        group.id,
        other_group.id,
      )

      get "/access-control/inherited.json", params: target_params.merge(user_id: member.id)

      expect(response.status).to eq(200)
      expect(response.parsed_body["inherited_acl"]).to contain_exactly(
        a_hash_including("id" => group.id, "permission" => "view", "target_id" => parent.id),
      )
    end

    it "returns the Security URL of the category that granted access" do
      SiteSetting.enable_category_moderation_acl = true
      SiteSetting.max_category_nesting = 3
      sign_in(Fabricate(:admin))
      root_category = Fabricate(:category, slug: "root")
      source_category = Fabricate(:category, parent_category: root_category, slug: "source")
      child_category = Fabricate(:category, parent_category: source_category)
      AccessControlList.bulk_insert_flattened_acl!(
        [AccessControlList.flat_acl_for(group, "moderate", apply_to_children: true)],
        source_category,
        "core",
      )

      get "/access-control/inherited.json",
          params: {
            target_type: "Category",
            target_id: child_category.id,
          }

      expect(response.status).to eq(200)
      expect(response.parsed_body["inherited_acl"]).to contain_exactly(
        a_hash_including(
          "id" => group.id,
          "inherited_from" => source_category.name,
          "inherited_from_url" => "/c/root/source/edit/security",
        ),
      )
    end

    it "returns an empty list for an authorised editor when no grants propagate" do
      Fabricate(
        :access_control_list_with_users,
        target: child,
        permission: "owner",
        users: [current_user],
      )

      get "/access-control/inherited.json", params: target_params

      expect(response.status).to eq(200)
      expect(response.parsed_body).to eq("inherited_acl" => [])
    end

    it "requires permission to edit the child's ACL" do
      get "/access-control/inherited.json",
          params: target_params.merge(user_id: User.maximum(:id) + 1)

      expect(response.status).to eq(403)
    end

    it "rejects a target type that has no parent provider" do
      get "/access-control/inherited.json",
          params: target_params.merge(target_type: EvaluateModificationRequestTestTarget.name)

      expect(response.status).to eq(400)
    end

    it "requires a target ID" do
      get "/access-control/inherited.json", params: target_params.except(:target_id)

      expect(response.status).to eq(400)
    end

    it "returns a 404 for a missing target" do
      get "/access-control/inherited.json",
          params: target_params.merge(target_id: Post.maximum(:id) + 1)

      expect(response.status).to eq(404)
    end

    it "returns a 404 for a missing user after authorisation" do
      Fabricate(
        :access_control_list_with_users,
        target: child,
        permission: "owner",
        users: [current_user],
      )

      get "/access-control/inherited.json",
          params: target_params.merge(user_id: User.maximum(:id) + 1)

      expect(response.status).to eq(404)
    end
  end

  describe "#evaluate" do
    fab!(:group)

    before do
      sign_in(current_user)
      group.add(current_user)
      I18n.backend.store_translations(
        :en,
        access_control_list: {
          errors: {
            evaluate_modification_request_test_target_user_will_lose_permission:
              "You will lose permission if you make this change. Continue?",
            evaluate_modification_request_test_target_user_will_lose_permission_on_create:
              "You will not have permission if you create this target. Continue?",
          },
        },
      )
    end

    it "allows creation with an ACL that omits a loss warning permission" do
      post "/access-control/evaluate.json",
           params: {
             target_type: "EvaluateModificationRequestTestTarget",
             new_acl: [{ type: "group", id: group.id, permission: "view" }],
           },
           as: :json

      expect(response.status).to eq(200)
      expect(response.parsed_body).to include("current_user_will_lose_permissions" => false)
    end

    it "retains edit wording when an existing target would lose a warning permission" do
      post "/access-control/evaluate.json",
           params: {
             target_id: Fabricate(:post).id,
             target_type: "EvaluateModificationRequestTestTarget",
             new_acl: [{ type: "group", id: group.id, permission: "view" }],
           },
           as: :json

      expect(response.status).to eq(422)
      expect(response.parsed_body["errors"]).to contain_exactly(
        "You will lose permission if you make this change. Continue?",
      )
    end

    context "when the target type inherits ACLs" do
      before do
        provider =
          Class.new do
            const_set(:PERMISSIONS, { "view" => "view" }.freeze)

            def self.child_model = EvaluateModificationRequestTestTarget

            def self.parent_model = EvaluateModificationRequestTestTarget

            def self.parent_pairs
              child_model.none.select("id AS child_id, id AS parent_id")
            end
          end
        DiscoursePluginRegistry.stubs(:acl_parent_providers).returns([provider])
      end

      it "returns a 404 when the target does not exist" do
        post "/access-control/evaluate.json",
             params: {
               target_id: Post.maximum(:id).to_i + 1,
               target_type: EvaluateModificationRequestTestTarget.name,
             },
             as: :json

        expect(response.status).to eq(404)
      end

      it "returns a 403 when the actor cannot edit the target ACL" do
        post "/access-control/evaluate.json",
             params: {
               target_id: Fabricate(:post).id,
               target_type: EvaluateModificationRequestTestTarget.name,
             },
             as: :json

        expect(response.status).to eq(403)
      end
    end

    it "warns an existing owner who removes their final permission" do
      target = Fabricate(:post).becomes(EvaluateModificationRequestTestTarget)
      Fabricate(
        :access_control_list_with_users,
        target:,
        permission: Acl::Permissions::OWNER,
        users: [current_user],
      )
      EvaluateModificationRequestTestTarget.stubs(:loss_warning_permissions).returns([])

      post "/access-control/evaluate.json",
           params: {
             target_id: target.id,
             target_type: "EvaluateModificationRequestTestTarget",
             new_acl: [],
           },
           as: :json

      expect(response.status).to eq(422)
      expect(response.parsed_body["errors"]).to contain_exactly(
        I18n.t("access_control_list.errors.user_will_not_have_permission"),
      )
    end

    it "allows an existing owner to retain a direct loss warning permission" do
      target = Fabricate(:post).becomes(EvaluateModificationRequestTestTarget)
      Fabricate(
        :access_control_list_with_users,
        target:,
        permission: Acl::Permissions::OWNER,
        users: [current_user],
      )

      post "/access-control/evaluate.json",
           params: {
             target_id: target.id,
             target_type: "EvaluateModificationRequestTestTarget",
             new_acl: [{ type: "user", id: current_user.id, permission: "manage" }],
           },
           as: :json

      expect(response.status).to eq(200)
      expect(response.parsed_body).to include("current_user_will_lose_permissions" => false)
    end

    it "allows creation with an empty ACL" do
      EvaluateModificationRequestTestTarget.stubs(:loss_warning_permissions).returns([])

      post "/access-control/evaluate.json",
           params: {
             target_type: "EvaluateModificationRequestTestTarget",
             new_acl: [],
           },
           as: :json

      expect(response.status).to eq(200)
      expect(response.parsed_body).to include("current_user_will_lose_permissions" => false)
    end

    context "when evaluating a persisted category" do
      fab!(:category)
      fab!(:admin)

      before { SiteSetting.enable_category_moderation_acl = true }

      it "allows a site admin without a personal grant" do
        sign_in(admin)

        post "/access-control/evaluate.json",
             params: {
               target_id: category.id,
               target_type: "Category",
               new_acl: [],
             },
             as: :json

        expect(response.status).to eq(200)
        expect(response.parsed_body).to include("current_user_will_lose_permissions" => false)
      end

      it "still denies a non-admin" do
        post "/access-control/evaluate.json",
             params: {
               target_id: category.id,
               target_type: "Category",
               new_acl: [],
             },
             as: :json

        expect(response.status).to eq(403)
      end
    end
  end
end
