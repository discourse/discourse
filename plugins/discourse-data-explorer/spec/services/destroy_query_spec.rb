# frozen_string_literal: true

RSpec.describe DiscourseDataExplorer::DestroyQuery do
  describe ".call" do
    subject(:result) { described_class.call(params:, guardian: actor.guardian) }

    fab!(:actor, :admin)
    fab!(:query)

    let(:id) { query.id.to_s }
    let(:params) { { id: } }

    before { SiteSetting.data_explorer_enabled = true }

    context "when the actor is not an admin" do
      fab!(:actor, :moderator)

      it { is_expected.to fail_a_policy(:can_destroy_query) }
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

    context "when everything is valid" do
      it { is_expected.to run_successfully }

      it "hides the query" do
        expect { result }.to change { query.reload.hidden }.to(true)
      end

      context "when the query is mounted on the admin dashboard" do
        let!(:dashboard_report) do
          Fabricate(
            :admin_dashboard_report,
            source: DiscourseDataExplorer::AdminDashboardReportProvider::SOURCE_NAME,
            identifier: query.id.to_s,
          )
        end

        it "unmounts the query from the admin dashboard" do
          expect { result }.to change { AdminDashboardReport.exists?(dashboard_report.id) }.to(
            false,
          )
        end
      end

      context "when the query is a persisted default" do
        fab!(:query) { Fabricate(:query, id: -1) }

        it "hides the query" do
          expect { result }.to change { query.reload.hidden }.to(true)
        end
      end
    end
  end
end
