# frozen_string_literal: true

RSpec.describe AccessControlList::EvaluateModification do
  describe described_class::Contract, type: :model do
    it { is_expected.to allow_values(nil, 1).for(:target_id) }
    it { is_expected.to validate_presence_of(:target_type) }
  end

  describe ".call" do
    subject(:result) { described_class.call(params:, **dependencies) }

    fab!(:current_user, :user)

    let(:params) { { new_acl:, target_id:, target_type: } }
    let(:dependencies) { { guardian: } }
    let(:guardian) { current_user.guardian }
    let(:new_acl) do
      [{ type: "group", id: Group::AUTO_GROUPS[:logged_in_users], permission: "view" }]
    end
    let(:target) { Fabricate(:post).becomes(EvaluateModificationTestTargetClass) }
    let(:target_id) { target.id }
    let(:target_type) { "EvaluateModificationTestTargetClass" }

    class EvaluateModificationTestTargetClass < ActiveRecord::Base
      include AclTarget

      self.table_name = "posts"

      ACL_PERMISSIONS = Acl::Permissions.new(:view, :edit, :manage)

      def self.mandatory_acl
        [{ type: :group, id: Group::AUTO_GROUPS[:admins], permission: "manage" }]
      end

      def self.loss_warning_permissions
        []
      end
    end

    context "when the target type does not exist" do
      let(:target_type) { "UnknownAclTarget" }

      it { is_expected.to fail_to_find_a_model(:target_type_klass) }
    end

    context "when the target type inherits ACLs" do
      class EvaluateModificationTestParentProvider
        PERMISSIONS = { "view" => "view" }.freeze

        def self.child_model = EvaluateModificationTestTargetClass

        def self.parent_model = EvaluateModificationTestTargetClass

        def self.parent_pairs
          child_model.none.select("id AS child_id, id AS parent_id")
        end
      end

      before do
        DiscoursePluginRegistry.stubs(:acl_parent_providers).returns(
          [EvaluateModificationTestParentProvider],
        )
      end

      context "when the target does not exist" do
        let(:target_id) { Post.maximum(:id).to_i + 1 }

        it { is_expected.to fail_to_find_a_model(:target) }
      end

      context "when the actor cannot edit the target ACL" do
        it { is_expected.to fail_a_policy(:can_edit_acl) }
      end
    end

    context "when an existing owner removes ownership without retaining another grant" do
      let(:new_acl) { [] }

      before do
        Fabricate(
          :access_control_list_with_users,
          target:,
          permission: Acl::Permissions::OWNER,
          users: [current_user],
        )
      end

      it { is_expected.to fail_a_policy(:user_will_have_permission) }
    end

    context "when an existing owner retains a direct loss warning permission" do
      let(:new_acl) { [{ type: "user", id: current_user.id, permission: "manage" }] }

      before do
        Fabricate(
          :access_control_list_with_users,
          target:,
          permission: Acl::Permissions::OWNER,
          users: [current_user],
        )
        EvaluateModificationTestTargetClass.stubs(:loss_warning_permissions).returns(["manage"])
      end

      it { is_expected.to run_successfully }
    end

    context "when creating a target with an empty ACL" do
      let(:new_acl) { [] }
      let(:target_id) { nil }

      it { is_expected.to run_successfully }
    end

    context "when creating a target with a loss warning permission" do
      let(:new_acl) { [] }
      let(:target_id) { nil }

      before do
        EvaluateModificationTestTargetClass.stubs(:loss_warning_permissions).returns(["manage"])
      end

      it { is_expected.to run_successfully }
    end

    context "when the new ACL is empty but the target has mandatory ACL entries that cover the current user" do
      let(:new_acl) { [] }

      before do
        current_user.grant_admin!
        guardian.user.reload
      end

      it { is_expected.to run_successfully }
    end

    context "when the new ACL is not empty" do
      fab!(:group)
      let(:new_acl) { [{ type: "group", id: group.id, permission: "edit" }] }

      context "when a group in the new ACL grants the current user permission" do
        before do
          group.add(current_user)
          guardian.user.reload
        end

        it { is_expected.to run_successfully }
      end

      context "when a user in the new ACL grants the current user permission" do
        let(:new_acl) { [{ type: "user", id: current_user.id, permission: "edit" }] }

        it { is_expected.to run_successfully }
      end

      context "when no entries grant the current user permission" do
        it { is_expected.to fail_a_policy(:user_will_have_permission) }
      end

      context "when the new ACL is missing a loss warning permission defined by the target" do
        before do
          EvaluateModificationTestTargetClass.stubs(:loss_warning_permissions).returns(["manage"])
        end

        it { is_expected.to fail_a_policy(:user_will_not_lose_permission) }
      end

      context "when the current user is a proposed owner" do
        let(:new_acl) do
          [{ type: "user", id: current_user.id, permission: Acl::Permissions::OWNER }]
        end

        before do
          EvaluateModificationTestTargetClass.stubs(:loss_warning_permissions).returns(["manage"])
        end

        it { is_expected.to run_successfully }
      end
    end

    context "when evaluating a persisted category" do
      fab!(:category)
      fab!(:admin)

      let(:target_type) { "Category" }
      let(:target_id) { category.id }
      let(:guardian) { admin.guardian }
      let(:new_acl) { [] }

      before { SiteSetting.enable_category_moderation_acl = true }

      context "when the actor is a site admin without a personal grant" do
        it { is_expected.to run_successfully }
      end

      context "when the category ACL feature is disabled" do
        before { SiteSetting.enable_category_moderation_acl = false }

        it { is_expected.to fail_a_policy(:user_will_have_permission) }
      end

      context "when the actor is not an admin" do
        let(:guardian) { current_user.guardian }

        it { is_expected.to fail_a_policy(:can_edit_acl) }
      end
    end
  end
end
