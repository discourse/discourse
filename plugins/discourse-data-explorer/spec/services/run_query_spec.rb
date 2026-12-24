# frozen_string_literal: true

RSpec.describe DiscourseDataExplorer::RunQuery do
  describe described_class::Contract, type: :model do
    subject(:contract) { described_class.new(params) }

    let(:params) { { query_id: 1 } }

    it { is_expected.to validate_presence_of(:query_id) }

    it do
      is_expected.to validate_numericality_of(:limit)
        .only_integer
        .is_greater_than_or_equal_to(0)
        .is_less_than_or_equal_to(DiscourseDataExplorer::QUERY_RESULT_MAX_LIMIT)
    end

    it { is_expected.to allow_value({ "foo" => 23 }).for(:params) }
    it { is_expected.not_to allow_values(nil, "invalid").for(:params).with_message(:invalid) }

    it { is_expected.to allow_values(true, false).for(:explain) }
    it { is_expected.not_to allow_value(nil).for(:explain).with_message(:invalid) }

    context "when optional attributes are omitted" do
      it { is_expected.to be_valid }

      it "applies the default execution options" do
        expect(contract).to have_attributes(
          params: {
          },
          limit: SiteSetting.data_explorer_query_result_limit,
          explain: false,
        )
      end
    end
  end

  describe ".call" do
    subject(:result) { described_class.call(params:, **dependencies) }

    fab!(:actor, :admin)
    fab!(:group)
    fab!(:query) do
      Fabricate(
        :query,
        sql: "-- [params]\n-- int :value = 10\nSELECT :value AS value",
        user: actor,
        last_run_at: nil,
      )
    end

    let(:dependencies) { { guardian: } }
    let(:guardian) { actor.guardian }
    let(:query_id) { query.id.to_s }
    let(:params) { { query_id: } }
    let(:query_run) { result.query_run }

    before do
      SiteSetting.data_explorer_enabled = true
      freeze_time
    end

    after { DiscourseDataExplorer::QueryRunner.invalidate(query.id) }

    context "when the actor is anonymous" do
      let(:guardian) { Guardian.new }

      it { is_expected.to fail_a_policy(:can_run_queries) }
    end

    context "when data is invalid" do
      let(:params) { { query_id:, limit: DiscourseDataExplorer::QUERY_RESULT_MAX_LIMIT + 1 } }

      it { is_expected.to fail_a_contract }
    end

    context "when the query does not exist" do
      let(:query_id) { DiscourseDataExplorer::Query.maximum(:id).next.to_s }

      it { is_expected.to fail_to_find_a_model(:query) }
    end

    context "when the query is hidden" do
      before { query.update!(hidden: true) }

      it { is_expected.to fail_to_find_a_model(:query) }
    end

    context "when the actor cannot access the query" do
      fab!(:actor, :user)

      it { is_expected.to fail_a_policy(:can_access_query) }
    end

    context "when a non-admin requests an explain plan" do
      fab!(:actor, :user)

      let(:params) { { query_id:, explain: true } }

      before do
        group.add(actor)
        query.groups = [group]
      end

      it { is_expected.to fail_a_policy(:can_explain_query) }
    end

    context "when query execution fails" do
      let(:params) { { query_id:, params: { "value" => "not_an_int" } } }

      it { is_expected.to fail_a_policy(:execution_succeeded) }
    end

    context "when everything is valid" do
      let(:params) { { query_id:, params: { "value" => "23" }, limit: 5, explain: true } }

      context "when the actor accesses the query through a group" do
        fab!(:actor, :user)

        let(:params) { { query_id: } }

        before do
          group.add(actor)
          query.groups = [group]
        end

        it { is_expected.to run_successfully }

        it "runs with the default parameter values" do
          expect(query_run).to have_attributes(rows: [[10]], explain_plan: nil)
        end
      end

      it { is_expected.to run_successfully }

      it "builds a query run with the execution result" do
        expect(query_run).to have_attributes(
          id: be_present,
          query_id: query.id,
          limit: 5,
          explain: true,
          columns: ["value"],
          rows: [[23]],
          params: {
            "value" => "23",
          },
          result_count: 1,
          explain_plan: a_string_including("Result"),
        )
      end

      it "updates the query last run time" do
        expect { result }.to change { query.reload.last_run_at }.to(eq_time(Time.current))
      end

      it "logs a query stat row" do
        expect { result }.to change {
          DiscourseDataExplorer::QueryStat.where(query_id: query.id).sum(:total_runs)
        }.by(1)
      end

      it "counts the run against the latest version" do
        version = query.versions.create!(version_number: 1, name: query.name, sql: query.sql)

        expect { result }.to change { version.reload.run_count }.by(1)
      end
    end
  end
end
