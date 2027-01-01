# frozen_string_literal: true

RSpec.describe Admin::Config::FlagsController do
  fab!(:admin)
  fab!(:moderator)
  fab!(:user)

  describe "#move" do
    let(:flag) { Flag.find_by(name_key: "notify_moderators") }

    context "when logged in as an admin" do
      before { sign_in(admin) }

      context "with a position in range" do
        let!(:original_positions) { Flag.unscoped.pluck(:id, :position).to_h }

        # DO NOT REMOVE: saving a flag reloads the cached flag types after
        # commit, so the moved order will leak to other examples otherwise.
        after do
          original_positions.each { |id, position| Flag.unscoped.where(id:).update_all(position:) }
          Flag.reset_flag_settings!
        end

        it "moves the flag and returns 204" do
          put "/admin/config/flags/#{flag.id}/move.json", params: { position: 1 }

          expect(response.status).to eq(204)
          expect(response.body).to be_empty
          expect(Flag.order(:position).map(&:name)).to eq(
            %w[notify_user off_topic notify_moderators inappropriate spam illegal],
          )
        end
      end

      it "returns 404 when the flag does not exist" do
        put "/admin/config/flags/0/move.json", params: { position: 1 }

        expect(response.status).to eq(404)
      end

      it "returns 403 when the flag is notify_user" do
        put "/admin/config/flags/#{Flag.find_by(name_key: "notify_user").id}/move.json",
            params: {
              position: 1,
            }

        expect(response.status).to eq(403)
      end

      it "returns 422 with an explanatory error when the position is out of range" do
        put "/admin/config/flags/#{flag.id}/move.json", params: { position: 5 }

        expect(response.status).to eq(422)
        expect(response.parsed_body["errors"]).to contain_exactly(I18n.t("flags.errors.wrong_move"))
      end

      it "returns 400 when the position is missing or negative" do
        put "/admin/config/flags/#{flag.id}/move.json"
        expect(response.status).to eq(400)

        put "/admin/config/flags/#{flag.id}/move.json", params: { position: -1 }
        expect(response.status).to eq(400)
      end
    end

    it "returns 403 for a moderator" do
      sign_in(moderator)

      put "/admin/config/flags/#{flag.id}/move.json", params: { position: 1 }

      expect(response.status).to eq(403)
    end

    it "returns 404 for a regular user" do
      sign_in(user)

      put "/admin/config/flags/#{flag.id}/move.json", params: { position: 1 }

      expect(response.status).to eq(404)
    end

    it "returns 404 for an anonymous user" do
      put "/admin/config/flags/#{flag.id}/move.json", params: { position: 1 }

      expect(response.status).to eq(404)
    end
  end

  describe "custom flag lifecycle" do
    # DO NOT REMOVE: flag changes reload the cached flag types after commit.
    after { Flag.reset_flag_settings! }

    let(:custom_flag) do
      Fabricate(:flag, name: "custom flag", description: "a custom flag", applies_to: %w[Post])
    end

    context "when logged in as an admin" do
      before { sign_in(admin) }

      # parity: flags.api.create
      it "creates a custom flag and logs it" do
        post "/admin/config/flags.json",
             params: {
               name: "new flag",
               description: "flag description",
               applies_to: %w[Post Topic],
               enabled: true,
               require_message: false,
               auto_action_type: false,
             }

        expect(response.status).to eq(200)
        flag = Flag.find_by(name: "new flag")
        expect(flag).to have_attributes(applies_to: %w[Post Topic], enabled: true, system?: false)
        expect(response.parsed_body["flag"]["name"]).to eq("new flag")
        expect(UserHistory.where(custom_type: "create_flag").count).to eq(1)
      end

      # parity: flags.api.create.unique-name
      it "refuses a second custom flag with the same name" do
        custom_flag

        post "/admin/config/flags.json",
             params: {
               name: "custom flag",
               description: "again",
               applies_to: %w[Post],
             }

        expect(response.status).to eq(422)
        expect(response.parsed_body["errors"]).to eq([I18n.t("flags.errors.unique_name")])
      end

      # parity: flags.api.create.limit
      it "refuses to create a flag once custom_flags_limit is reached" do
        SiteSetting.custom_flags_limit = 1
        custom_flag

        post "/admin/config/flags.json",
             params: {
               name: "one too many",
               description: "x",
               applies_to: %w[Post],
             }

        expect(response.status).to eq(403)
      end

      # parity: flags.api.create.invalid
      it "returns 400 when the name is missing" do
        post "/admin/config/flags.json", params: { description: "x", applies_to: %w[Post] }

        expect(response.status).to eq(400)
      end

      # parity: flags.api.update
      it "updates a custom flag" do
        put "/admin/config/flags/#{custom_flag.id}.json",
            params: {
              name: "renamed",
              description: "new description",
              applies_to: %w[Topic],
              enabled: true,
              require_message: false,
              auto_action_type: false,
            }

        expect(response.status).to eq(200)
        expect(custom_flag.reload).to have_attributes(
          name: "renamed",
          description: "new description",
          applies_to: %w[Topic],
        )
      end

      # parity: flags.api.update.system
      it "refuses to edit a system flag" do
        flag = Flag.find_by(name_key: "off_topic")

        put "/admin/config/flags/#{flag.id}.json",
            params: {
              name: "renamed",
              description: "x",
              applies_to: %w[Post],
            }

        expect(response.status).to eq(422)
        expect(response.parsed_body["errors"]).to eq([I18n.t("flags.errors.system")])
      end

      # parity: flags.api.destroy
      it "deletes an unused custom flag and logs it" do
        delete "/admin/config/flags/#{custom_flag.id}.json"

        expect(response.status).to eq(200)
        expect(Flag.exists?(custom_flag.id)).to eq(false)
        expect(UserHistory.where(custom_type: "delete_flag").count).to eq(1)
      end

      # parity: flags.api.destroy.system
      it "refuses to delete a system flag" do
        flag = Flag.find_by(name_key: "off_topic")

        delete "/admin/config/flags/#{flag.id}.json"

        expect(response.status).to eq(422)
        expect(response.parsed_body["errors"]).to eq([I18n.t("flags.errors.system")])
        expect(Flag.exists?(flag.id)).to eq(true)
      end

      # parity: flags.api.destroy.used
      it "refuses to delete a custom flag that has been used" do
        Fabricate(:post_action, post_action_type_id: custom_flag.id)

        delete "/admin/config/flags/#{custom_flag.id}.json"

        expect(response.status).to eq(422)
        expect(response.parsed_body["errors"]).to eq([I18n.t("flags.errors.used")])
        expect(Flag.exists?(custom_flag.id)).to eq(true)
      end

      # parity: flags.api.toggle
      it "toggles a flag on and off and logs it" do
        flag = Flag.find_by(name_key: "off_topic")

        put "/admin/config/flags/#{flag.id}/toggle.json"

        expect(response.status).to eq(200)
        expect(flag.reload.enabled).to eq(false)
        expect(UserHistory.where(custom_type: "toggle_flag").count).to eq(1)

        put "/admin/config/flags/#{flag.id}/toggle.json"

        expect(flag.reload.enabled).to eq(true)
      end

      # parity: flags.api.toggle.missing
      # The controller maps a missing :message model to 404, but the service's
      # model is :flag, so an unknown id falls through to the generic failure.
      it "returns 422 when toggling a flag that does not exist" do
        put "/admin/config/flags/0/toggle.json"

        expect(response.status).to eq(422)
      end

      context "when reordering" do
        let!(:original_positions) { Flag.unscoped.pluck(:id, :position).to_h }

        after do
          original_positions.each { |id, position| Flag.unscoped.where(id:).update_all(position:) }
        end

        # parity: flags.api.reorder
        it "swaps the flag with its neighbour" do
          off_topic = Flag.find_by(name_key: "off_topic")
          inappropriate = Flag.find_by(name_key: "inappropriate")
          before_order = Flag.where.not(name_key: "notify_user").order(:position).pluck(:name_key)
          expect(before_order.index("inappropriate")).to eq(before_order.index("off_topic") + 1)

          put "/admin/config/flags/#{inappropriate.id}/reorder/up.json"

          expect(response.status).to eq(200)
          expect(inappropriate.reload.position).to be < off_topic.reload.position
        end

        # parity: flags.api.reorder.edges
        it "refuses to move the first flag up" do
          first = Flag.where.not(name_key: "notify_user").order(:position).first

          put "/admin/config/flags/#{first.id}/reorder/up.json"

          expect(response.status).to eq(422)
          expect(response.parsed_body["errors"]).to eq([I18n.t("flags.errors.wrong_move")])
        end

        # parity: flags.api.reorder.notify-user
        it "returns 403 for notify_user, which stays first" do
          flag = Flag.find_by(name_key: "notify_user")

          put "/admin/config/flags/#{flag.id}/reorder/down.json"

          expect(response.status).to eq(403)
        end
      end
    end

    # parity: flags.api.access
    it "returns 403 for a moderator and 404 for a user on every write" do
      [[moderator, 403], [user, 404]].each do |who, status|
        sign_in(who)

        post "/admin/config/flags.json",
             params: {
               name: "x",
               description: "x",
               applies_to: %w[Post],
             }
        expect(response.status).to eq(status)
        put "/admin/config/flags/#{custom_flag.id}/toggle.json"
        expect(response.status).to eq(status)
        delete "/admin/config/flags/#{custom_flag.id}.json"
        expect(response.status).to eq(status)
      end

      expect(custom_flag.reload.enabled).to eq(true)
    end
  end
end
