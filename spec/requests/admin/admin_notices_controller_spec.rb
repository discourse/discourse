# frozen_string_literal: true

RSpec.describe Admin::AdminNoticesController do
  fab!(:admin)
  fab!(:moderator)
  fab!(:admin_notice)

  describe "#destroy" do
    # parity: dashboard.notices.dismiss
    it "dismisses the notice and ignores its problem check" do
      tracker =
        ProblemCheckTracker.create!(identifier: "test_notice", target: ProblemCheck::NO_TARGET)
      sign_in(admin)

      delete "/admin/admin_notices/#{admin_notice.id}.json"

      expect(response.status).to eq(200)
      expect(AdminNotice.exists?(admin_notice.id)).to eq(false)
      expect(tracker.reload.ignored?).to eq(true)
    end

    # parity: dashboard.notices.dismiss.missing
    it "succeeds for a notice that is already gone" do
      sign_in(admin)

      delete "/admin/admin_notices/0.json"

      expect(response.status).to eq(200)
    end

    # parity: dashboard.notices.dismiss.access
    it "returns 404 for a moderator" do
      sign_in(moderator)

      delete "/admin/admin_notices/#{admin_notice.id}.json"

      expect(response.status).to eq(404)
      expect(AdminNotice.exists?(admin_notice.id)).to eq(true)
    end
  end
end
