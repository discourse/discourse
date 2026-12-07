# frozen_string_literal: true

RSpec.describe Categories::UpdateCategory do
  describe ".call" do
    subject(:result) do
      described_class.call(
        params:,
        guardian:,
        category:,
        attributes:,
        log_attributes: attributes.dup,
      )
    end

    fab!(:admin)
    fab!(:moderator)
    fab!(:group)
    fab!(:category)

    let(:guardian) { admin.guardian }
    let(:attributes) { { name: "Renamed" }.with_indifferent_access }
    let(:acl_entries) { [{ type: :group, id: group.id, permission: "moderate" }] }
    let(:params) { { acl_entries: } }

    context "when a non-admin sends an ACL" do
      let(:guardian) { moderator.guardian }

      before { Guardian.any_instance.stubs(:can_edit?).returns(true) }

      it { is_expected.to fail_a_policy(:can_assign_moderation_acl) }

      it "changes nothing" do
        expect { result }.not_to change { AccessControlList.count }
        expect(category.reload.name).not_to eq("Renamed")
      end
    end

    context "when acl_entries is omitted" do
      let(:params) { {} }

      it "saves the category without touching the ACL" do
        expect { result }.not_to change { AccessControlList.count }
        expect(result).to run_successfully
        expect(category.reload.name).to eq("Renamed")
      end
    end

    context "when acl_entries is given" do
      it "saves the category and the ACL together" do
        expect(result).to run_successfully
        expect(category.reload.name).to eq("Renamed")
        expect(category.permission_acl.group_has_permission?(group, "moderate")).to eq(true)
      end
    end

    context "when the ordinary save fails" do
      let(:attributes) { { name: "" }.with_indifferent_access }

      it "rolls the ACL back" do
        expect(result).to fail_a_step(:save_category)
        expect(AccessControlList.where(target: category)).to be_empty
      end
    end

    context "when a nested service returns a failure" do
      let(:params) { { category_type_site_settings: { "some_setting" => "value" } } }

      before { SiteSetting::Update.stubs(:call).returns(stub(failure?: true)) }

      it "still saves the category" do
        expect(result).to run_successfully
        expect(category.reload.name).to eq("Renamed")
      end
    end

    context "when the ACL is invalid" do
      let(:acl_entries) do
        [
          { type: :group, id: group.id, permission: "moderate" },
          { type: :group, id: group.id, permission: "manage_private_spaces" },
        ]
      end

      it { is_expected.to fail_a_contract }

      it "does not save the category" do
        result
        expect(category.reload.name).not_to eq("Renamed")
      end
    end
  end
end
