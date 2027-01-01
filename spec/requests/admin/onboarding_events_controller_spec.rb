# frozen_string_literal: true

RSpec.describe Admin::OnboardingEventsController do
  fab!(:admin)
  fab!(:user)

  describe "#create" do
    context "when signed in as an admin" do
      before { sign_in(admin) }

      # parity: onboarding-banner.events
      it "logs a staff action for a completed step" do
        post "/admin/onboarding/events.json",
             params: {
               event: "step_completed",
               step: "select_theme",
             }

        expect(response.status).to eq(204)

        log = UserHistory.last
        expect(log.action).to eq(UserHistory.actions[:admin_onboarding_step_completed])
        expect(log.acting_user_id).to eq(admin.id)
        expect(log.subject).to eq("select_theme")
      end

      # parity: onboarding-banner.events
      it "logs a step once, however often it's reported" do
        2.times do
          post "/admin/onboarding/events.json",
               params: {
                 event: "step_completed",
                 step: "select_theme",
               }
        end

        expect(response.status).to eq(204)
        expect(
          UserHistory.where(
            action: UserHistory.actions[:admin_onboarding_step_completed],
            subject: "select_theme",
          ).count,
        ).to eq(1)
      end

      # parity: onboarding-banner.events
      it "logs a completed category step" do
        post "/admin/onboarding/events.json",
             params: {
               event: "step_completed",
               step: "create_category",
             }

        expect(response.status).to eq(204)
        expect(UserHistory.last.subject).to eq("create_category")
      end

      # parity: onboarding-banner.events
      it "logs a staff action when onboarding is completed" do
        post "/admin/onboarding/events.json", params: { event: "completed" }

        expect(response.status).to eq(204)
        expect(UserHistory.last.action).to eq(UserHistory.actions[:admin_onboarding_completed])
      end

      # parity: onboarding-banner.events
      it "logs a staff action when onboarding is dismissed" do
        post "/admin/onboarding/events.json", params: { event: "dismissed" }

        expect(response.status).to eq(204)
        expect(UserHistory.last.action).to eq(UserHistory.actions[:admin_onboarding_dismissed])
      end

      # parity: onboarding-banner.events.invalid
      it "rejects an unknown event without logging" do
        expect {
          post "/admin/onboarding/events.json", params: { event: "something_else" }
        }.not_to change { UserHistory.count }

        expect(response.status).to eq(400)
      end

      # parity: onboarding-banner.events.invalid
      it "rejects an unknown step without logging" do
        expect {
          post "/admin/onboarding/events.json",
               params: {
                 event: "step_completed",
                 step: "not_a_step",
               }
        }.not_to change { UserHistory.count }

        expect(response.status).to eq(400)
      end
    end

    # parity: onboarding-banner.events.access
    it "denies access to a moderator" do
      sign_in(Fabricate(:moderator))

      expect {
        post "/admin/onboarding/events.json", params: { event: "completed" }
      }.not_to change { UserHistory.count }

      expect(response.status).to eq(403)
    end

    # parity: onboarding-banner.events.access
    it "denies access to a regular user" do
      sign_in(user)

      expect {
        post "/admin/onboarding/events.json", params: { event: "completed" }
      }.not_to change { UserHistory.count }

      expect(response.status).to eq(404)
    end

    # parity: onboarding-banner.events.access
    it "denies access to an anonymous user" do
      expect {
        post "/admin/onboarding/events.json", params: { event: "completed" }
      }.not_to change { UserHistory.count }

      expect(response.status).to eq(404)
    end
  end
end
