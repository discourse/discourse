# frozen_string_literal: true

RSpec.describe DiscourseDataExplorer::RestoreQueryVersion do
  describe described_class::Contract, type: :model do
    it { is_expected.to validate_presence_of(:query_id) }
    it { is_expected.to validate_presence_of(:version_number) }
  end

  describe ".call" do
    subject(:result) { described_class.call(params:, guardian: actor.guardian) }

    fab!(:actor, :admin)
    fab!(:author, :admin)
    fab!(:query) { Fabricate(:query, name: "Signups", description: "Per day", sql: "SELECT 1") }

    let(:query_id) { query.id }
    let(:version_number) { 1 }
    let(:params) { { query_id:, version_number: } }
    let(:cache) { DiscourseDataExplorer::QueryResultCache }

    before do
      query.update!(name: "Signups by week", description: "Per week", sql: "SELECT 2")
      query.record_version!(user: author)
    end

    context "when the actor is not an admin" do
      fab!(:actor, :moderator)

      it { is_expected.to fail_a_policy(:can_restore_query_version) }
    end

    context "when the version number is missing" do
      let(:version_number) { nil }

      it { is_expected.to fail_a_contract }
    end

    context "when the query does not exist" do
      let(:query_id) { DiscourseDataExplorer::Query.maximum(:id).next }

      it { is_expected.to fail_to_find_a_model(:query) }
    end

    context "when the query is deleted" do
      before { query.update!(hidden: true) }

      it { is_expected.to fail_to_find_a_model(:query) }
    end

    context "when the version belongs to another query" do
      fab!(:other_query, :query)

      let(:version_number) { 3 }

      before { other_query.versions.create!(version_number: 3, name: "Other", sql: "SELECT 3") }

      it { is_expected.to fail_to_find_a_model(:version) }
    end

    context "when everything is valid" do
      it { is_expected.to run_successfully }

      it "restores the definition of the version" do
        result

        expect(query.reload).to have_attributes(
          name: "Signups",
          description: "Per day",
          sql: "SELECT 1",
        )
      end

      it "records the restored definition as a new version by the actor" do
        result

        expect(query.versions.order(:version_number).last).to have_attributes(
          version_number: 3,
          sql: "SELECT 1",
          user: actor,
        )
      end

      it "invalidates cached results" do
        cache.write(query.id, actor, {}, "rows" => [[1]])

        expect { result }.to change { cache.read(query.id, actor, {}) }.to(nil)
      end

      context "when the version is the current definition" do
        let(:version_number) { 2 }

        it { is_expected.to run_successfully }

        it "records no version" do
          expect { result }.not_to change { query.versions.count }
        end
      end
    end
  end
end
