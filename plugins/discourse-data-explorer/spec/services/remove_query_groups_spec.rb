# frozen_string_literal: true

RSpec.describe DiscourseDataExplorer::RemoveQueryGroups do
  describe described_class::Contract, type: :model do
    subject(:contract) { described_class.new(params) }

    let(:params) { {} }

    it { is_expected.to validate_presence_of(:group_ids) }
    it { is_expected.not_to allow_value([]).for(:group_ids).with_message(:blank) }
  end

  describe ".call" do
    subject(:result) { described_class.call(params:, guardian: actor.guardian) }

    fab!(:actor, :admin)
    fab!(:retained_group, :group)
    fab!(:removed_group, :group)
    fab!(:unattached_group, :group)
    fab!(:query) { Fabricate(:query, groups: [retained_group, removed_group]) }

    let(:id) { query.id.to_s }
    let(:group_ids) { [removed_group.id.to_s] }
    let(:params) { { id:, group_ids: } }
    let(:retained_membership) do
      DiscourseDataExplorer::QueryGroup.find_by!(query:, group: retained_group)
    end

    before { SiteSetting.data_explorer_enabled = true }

    context "when the actor is not an admin" do
      fab!(:actor, :moderator)

      it { is_expected.to fail_a_policy(:can_remove_query_groups) }
    end

    context "when the query does not exist" do
      let(:id) { DiscourseDataExplorer::Query.maximum(:id).next }

      it { is_expected.to fail_to_find_a_model(:query) }
    end

    context "when the query is hidden" do
      before { query.update!(hidden: true) }

      it { is_expected.to fail_to_find_a_model(:query) }
    end

    context "when the query is an unpersisted default" do
      let(:id) { "-1" }

      it { is_expected.to fail_to_find_a_model(:query) }
    end

    context "when group IDs are missing" do
      let(:params) { { id: } }

      it { is_expected.to fail_a_contract }
    end

    context "when everything is valid" do
      it { is_expected.to run_successfully }

      it "removes only the requested group" do
        expect { result }.to change { query.reload.group_ids }.to([retained_group.id])
      end

      it "preserves the membership record for retained groups" do
        expect { result }.not_to change {
          DiscourseDataExplorer::QueryGroup.find_by(query:, group: retained_group)&.id
        }.from(retained_membership.id)
      end

      context "when a requested group is absent or does not exist" do
        let(:group_ids) do
          [removed_group.id.to_s, unattached_group.id.to_s, Group.maximum(:id).next.to_s]
        end

        it { is_expected.to run_successfully }

        it "removes the attached requested group" do
          expect { result }.to change { query.reload.group_ids }.to([retained_group.id])
        end
      end

      context "when the query is a persisted default" do
        fab!(:query) do
          Fabricate(:query, id: -1, sql: "SELECT 42", groups: [retained_group, removed_group])
        end

        it { is_expected.to run_successfully }

        it "removes only the requested group" do
          expect { result }.to change { query.reload.group_ids }.to([retained_group.id])
        end
      end
    end
  end
end
