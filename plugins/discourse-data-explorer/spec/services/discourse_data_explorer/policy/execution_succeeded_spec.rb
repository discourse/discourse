# frozen_string_literal: true

RSpec.describe DiscourseDataExplorer::Policy::ExecutionSucceeded do
  subject(:policy) { described_class.new(context) }

  fab!(:actor, :admin)

  let(:guardian) { actor.guardian }
  let(:error) { nil }
  let(:query_run) do
    DiscourseDataExplorer::QueryRun.new(
      id: "run-1",
      query_id: 1,
      limit: 10,
      explain: false,
      result: {
        error:,
      },
    )
  end
  let(:context) { Service::Base::Context.build(guardian:, query_run:) }

  describe "#call" do
    subject(:passed) { policy.call }

    it { is_expected.to be(true) }

    context "when the query run has an error" do
      let(:error) { DiscourseDataExplorer::ValidationError.new("Invalid parameter") }

      it { is_expected.to be(false) }
    end
  end

  describe "#reason" do
    subject(:reason) { policy.reason }

    context "when the error is a validation error" do
      let(:error) { DiscourseDataExplorer::ValidationError.new("'not_an_int' is an invalid int") }

      it "returns the validation message without a class prefix" do
        expect(reason).to eq("'not_an_int' is an invalid int")
      end

      context "when the actor is a non-admin" do
        fab!(:actor, :user)

        it "returns the validation message without a class prefix" do
          expect(reason).to eq("'not_an_int' is an invalid int")
        end
      end
    end

    context "when the error is a database error" do
      let(:error) do
        ActiveRecord::StatementInvalid.new("PG::UndefinedColumn: missing_secret_column")
      end

      context "when the actor is an admin" do
        it "returns the formatted database error" do
          expect(reason).to eq(DiscourseDataExplorer::QueryErrorFormatter.message(error))
        end
      end

      context "when the actor is a non-admin" do
        fab!(:actor, :user)

        it "returns a generic execution error message" do
          expect(reason).to eq(I18n.t("discourse_data_explorer.errors.query_execution_failed"))
        end
      end
    end
  end
end
