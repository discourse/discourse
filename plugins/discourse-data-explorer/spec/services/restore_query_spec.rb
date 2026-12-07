# frozen_string_literal: true

RSpec.describe DiscourseDataExplorer::RestoreQuery do
  describe ".call" do
    subject(:result) { described_class.call(params:, guardian: actor.guardian) }

    fab!(:actor, :admin)
    fab!(:query) { Fabricate(:query, hidden: true) }

    let(:id) { query.id.to_s }
    let(:params) { { id: } }

    context "when the actor is not an admin" do
      fab!(:actor, :moderator)

      it { is_expected.to fail_a_policy(:can_restore_query) }
    end

    context "when the query does not exist" do
      let(:id) { DiscourseDataExplorer::Query.maximum(:id).next.to_s }

      it { is_expected.to fail_to_find_a_model(:query) }
    end

    context "when the query is an unpersisted default" do
      let(:id) { "-1" }

      it { is_expected.to fail_to_find_a_model(:query) }
    end

    context "when everything is valid" do
      context "when the query is already visible" do
        fab!(:query) { Fabricate(:query, hidden: false) }

        it { is_expected.to run_successfully }

        it "keeps the query visible" do
          expect { result }.not_to change { query.reload.hidden }
        end
      end

      context "when the query is a persisted default" do
        fab!(:query) { Fabricate(:query, id: -1, hidden: true) }

        it "restores the query" do
          expect { result }.to change { query.reload.hidden }.to(false)
        end
      end

      it { is_expected.to run_successfully }

      it "restores the query" do
        expect { result }.to change { query.reload.hidden }.to(false)
      end
    end
  end
end
