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

    it { is_expected.not_to allow_values(nil, "not-a-number", 5.5).for(:limit) }

    context "when optional attributes are omitted" do
      it { is_expected.to be_valid }

      it "applies the default execution options", :aggregate_failures do
        expect(contract.params).to eq({})
        expect(contract.limit).to eq(SiteSetting.data_explorer_query_result_limit)
        expect(contract.explain).to be(false)
      end
    end

    context "when params is provided" do
      let(:params) { super().merge(params: { "foo" => 23 }) }

      it do
        is_expected.to allow_values(
          { "foo" => 23 },
          { "flag" => false },
          { "empty" => nil },
          { "ids" => [1, 2] },
        ).for(:params)
      end

      it do
        is_expected.not_to allow_values(
          nil,
          "invalid",
          [1],
          { "nested" => { "bar" => 1 } },
          { "ids" => [[1]] },
          { "ids" => [{ "a" => 1 }] },
        ).for(:params).with_message(:invalid)
      end
    end

    context "when explain is provided" do
      let(:params) { super().merge(explain: true) }

      it { is_expected.to allow_values(true, false).for(:explain) }
      it { is_expected.not_to allow_value(nil).for(:explain).with_message(:invalid) }
    end

    describe "#query_params" do
      subject(:query_params) { contract.query_params }

      let(:params) do
        { query_id: 1, params: { count: 23, flag: false, empty: nil, ids: [1, nil, 2] } }
      end

      it "normalizes keys and scalar or list values to strings" do
        expect(query_params).to eq(
          "count" => "23",
          "flag" => "false",
          "empty" => nil,
          "ids" => "1,#null,2",
        )
      end
    end
  end

  describe ".call" do
    subject(:result) { described_class.call(params:, guardian:) }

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

    let(:guardian) { actor.guardian }
    let(:query_id) { query.id.to_s }
    let(:params) { { query_id: } }
    let(:query_run) { result.query_run }

    before do
      SiteSetting.data_explorer_enabled = true
      freeze_time
    end

    after { DiscourseDataExplorer::QueryRunner.invalidate(query.id) }

    shared_examples "records the run" do
      it "updates the query last run time" do
        expect { result }.to change { query.reload.last_run_at }.to(eq_time(Time.current))
      end

      it "logs a query stat row" do
        expect { result }.to change {
          DiscourseDataExplorer::QueryStat.where(query_id: query.id).sum(:total_runs)
        }.by(1)
      end
    end

    shared_examples "does not record the run" do
      it "leaves last_run_at and query stats unchanged" do
        expect { result }.not_to change {
          [
            query.reload.last_run_at,
            DiscourseDataExplorer::QueryStat.where(query_id: query.id).sum(:total_runs),
          ]
        }
      end
    end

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

    context "when the query is an unpersisted default" do
      let(:query_id) { "-1" }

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

    context "when parameter casting fails" do
      let(:params) { { query_id:, params: { "value" => "not_an_int" } } }

      context "when the actor is an admin" do
        it { is_expected.to fail_a_step(:execute_query) }

        it "returns the validation message without a class prefix", :aggregate_failures do
          expect(result["result.step.execute_query"].error).to include(
            "'not_an_int' is an invalid int",
          )
          expect(result["result.step.execute_query"].error).not_to include("ValidationError")
        end

        include_examples "does not record the run"
      end

      context "when the actor is a non-admin" do
        fab!(:actor, :user)

        before do
          group.add(actor)
          query.groups = [group]
        end

        it { is_expected.to fail_a_step(:execute_query) }

        it "returns the validation message without a class prefix", :aggregate_failures do
          expect(result["result.step.execute_query"].error).to include(
            "'not_an_int' is an invalid int",
          )
          expect(result["result.step.execute_query"].error).not_to include("ValidationError")
        end

        include_examples "does not record the run"
      end
    end

    context "when the query raises a database error" do
      fab!(:query) do
        Fabricate(:query, sql: "SELECT missing_secret_column FROM posts", last_run_at: nil)
      end

      context "when the actor is an admin" do
        it { is_expected.to fail_a_step(:execute_query) }

        it "returns the database error detail" do
          expect(result["result.step.execute_query"].error).to include("missing_secret_column")
        end

        include_examples "does not record the run"
      end

      context "when the actor is a non-admin" do
        fab!(:actor, :user)

        before do
          group.add(actor)
          query.groups = [group]
        end

        it { is_expected.to fail_a_step(:execute_query) }

        it "hides database error details" do
          expect(result["result.step.execute_query"].error).to eq(
            I18n.t("discourse_data_explorer.errors.query_execution_failed"),
          )
        end

        include_examples "does not record the run"
      end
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

        it "runs with the default parameter values", :aggregate_failures do
          expect(query_run.rows).to eq([[10]])
          expect(query_run.explain_plan).to be_nil
        end
      end

      context "when the query is a persisted default" do
        fab!(:query) { Fabricate(:query, id: -1, sql: "SELECT 1 AS value", last_run_at: nil) }

        let(:params) { { query_id: } }

        it { is_expected.to run_successfully }

        include_examples "records the run"
      end

      context "when boolean and array parameters are supplied" do
        fab!(:query) do
          Fabricate(
            :query,
            sql:
              "-- [params]\n-- boolean :flag = true\n-- int_list :ids\nSELECT :flag AS flag, ARRAY[:ids] AS ids",
            user: actor,
            last_run_at: nil,
          )
        end

        let(:params) { { query_id:, params: { "flag" => false, "ids" => [1, 2] } } }

        it { is_expected.to run_successfully }

        it "passes false and list parameters to the query" do
          expect(query_run.rows).to eq([[false, "{1,2}"]])
        end
      end

      it { is_expected.to run_successfully }

      it "builds a query run with the execution result", :aggregate_failures do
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

      include_examples "records the run"
    end
  end
end
