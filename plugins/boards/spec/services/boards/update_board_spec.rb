# frozen_string_literal: true

RSpec.describe Boards::UpdateBoard do
  describe Boards::UpdateBoard::Contract, type: :model do
    it { is_expected.to validate_presence_of(:id) }
  end

  describe ".call" do
    subject(:result) { Boards::UpdateBoard.call(params:, raw_board_params: raw, **dependencies) }

    fab!(:admin)
    fab!(:manager, :user)
    fab!(:outsider, :user)
    fab!(:manage_group, :group)
    fab!(:board) do
      board = Boards::Board.create!(name: "Old", slug: "old", created_by_id: admin.id)
      Fabricate(
        :access_control_list_with_groups,
        target: board,
        permission: "manage",
        groups: [manage_group],
      )
      Fabricate(:access_control_list_with_users, target: board, permission: "owner", users: [admin])
      board
    end
    fab!(:column) { board.columns.create!(title: "Col", position: 0) }

    let(:raw) { { "name" => "Updated" } }
    let(:params) { raw.merge("id" => board.id) }
    let(:dependencies) { { guardian: manager.guardian } }

    before do
      enable_current_plugin
      SiteSetting.boards_manage_board_allowed_groups = manage_group.id.to_s
      manage_group.add(manager)
      manage_group.add(admin)
    end

    context "when contract is invalid" do
      let(:params) { { id: nil } }

      it { is_expected.to fail_a_contract }
    end

    context "when board is not found" do
      let(:params) { { "id" => 0 } }

      it { is_expected.to fail_to_find_a_model(:board) }
    end

    context "when user cannot manage boards" do
      let(:dependencies) { { guardian: outsider.guardian } }

      it { is_expected.to fail_a_policy(:can_manage) }
    end

    it "logs only failed step names and preserves the board when the ACL contract fails" do
      raw["acl"] = [
        { type: "group", id: manage_group.id, permission: "manage" },
        { type: "user", id: outsider.id, permission: "view" },
      ]
      stored_acl = AccessControlList.where(target: board).flattened_list
      Rails
        .logger
        .expects(:warn)
        .with(
          "Failed to update ACL for board #{board.id} (2 ACL entries): failed steps: result.contract.default",
        )

      stub_const(AccessControlList, :MAX_ENTRIES, 1) do
        expect { result }.not_to change { Boards::BoardHistory.where(board:).count }
        expect(result).to fail_a_step(:update_acl)
        expect(board.reload.name).to eq("Old")
        expect(AccessControlList.where(target: board).flattened_list).to contain_exactly(
          *stored_acl,
        )
      end
    end

    context "when everything is valid" do
      it { is_expected.to run_successfully }

      it "updates the board" do
        result
        board.reload
        expect(board.name).to eq("Updated")
        expect(board.updated_by_id).to eq(manager.id)
      end

      it "tracks the board rename history" do
        result
        board.reload
        expect(board.history.first).to have_attributes(
          action: "board_renamed",
          acting_user_id: manager.id,
          board_id: board.id,
          details: {
            "previous_value" => "Old",
            "new_value" => "Updated",
          },
        )
      end

      it "replaces existing ACLs with mandatory ACLs when ACL params are empty" do
        raw["acl"] = []

        result

        manage_acl = AccessControlList.find_by!(target: board, permission: "manage")
        expect(manage_acl.allowed_group_ids).to contain_exactly(Group::AUTO_GROUPS[:admins])
        owner_acl = AccessControlList.find_by!(target: board, permission: "owner")
        expect(owner_acl.allowed_user_ids).to contain_exactly(admin.id)
      end

      context "when an owner adds a co-owner without submitting ACL params" do
        let(:raw) { { "owner_user_ids" => [admin.id, outsider.id] } }
        let(:dependencies) { { guardian: admin.guardian } }

        it "updates owners while preserving ordinary ACLs" do
          expect(result).to run_successfully
          expect(
            AccessControlList.find_by!(target: board, permission: "owner").allowed_user_ids,
          ).to(contain_exactly(admin.id, outsider.id))
          expect(
            AccessControlList.find_by!(target: board, permission: "manage").allowed_group_ids,
          ).to(contain_exactly(manage_group.id, Group::AUTO_GROUPS[:admins]))
        end
      end

      context "when the board is owned by the system user" do
        fab!(:system_owned_board) do
          board =
            Boards::Board.create!(
              name: "System owned",
              slug: "system-owned",
              created_by_id: Discourse::SYSTEM_USER_ID,
            )
          Fabricate(
            :access_control_list_with_users,
            target: board,
            permission: Acl::Permissions::OWNER,
            users: [Discourse.system_user],
          )
          Fabricate(
            :access_control_list_with_groups,
            target: board,
            permission: "manage",
            groups: [manage_group],
          )
          board
        end

        let(:raw) do
          { "name" => "Updated system board", "owner_user_ids" => [Discourse::SYSTEM_USER_ID] }
        end
        let(:params) { raw.merge("id" => system_owned_board.id) }
        let(:dependencies) { { guardian: admin.guardian } }

        it "updates unrelated settings while preserving the system owner" do
          expect(result).to run_successfully
          expect(system_owned_board.reload.name).to eq("Updated system board")
          expect(
            AccessControlList.find_by!(
              target: system_owned_board,
              permission: Acl::Permissions::OWNER,
            ).allowed_user_ids,
          ).to eq([Discourse::SYSTEM_USER_ID])
        end
      end

      context "when a non-owner manager changes owners" do
        let(:raw) { { "owner_user_ids" => [admin.id, outsider.id] } }

        it { is_expected.to fail_a_step(:update_acl) }
      end

      it "does not delete topic cards on unconstrained boards" do
        let_raw = { "name" => "Updated", "columns" => [{ "id" => column.id, "title" => "Col" }] }
        let_params = let_raw.merge("id" => board.id)

        board.cards.create!(
          topic_id: Fabricate(:topic).id,
          card_type: :topic,
          column_id: column.id,
          position: 0,
          created_by_id: admin.id,
        )

        expect {
          described_class.call(
            params: let_params,
            raw_board_params: let_raw,
            guardian: manager.guardian,
          )
        }.not_to change { board.cards.where(card_type: :topic).count }
      end

      context "with tag_names" do
        fab!(:existing_tag, :tag)

        let(:raw) { { "name" => "Updated", "tag_names" => [existing_tag.name, "brand-new"] } }

        context "when the user can create tags" do
          let(:dependencies) { { guardian: admin.guardian } }

          it "resolves existing tags and creates new ones" do
            result
            board.reload
            expect(board.tag_ids).to contain_exactly(
              existing_tag.id,
              Tag.find_by(name: "brand-new").id,
            )
          end
        end

        it "fails when the user cannot create tags and a tag is missing" do
          expect { result }.to raise_error(
            Discourse::InvalidParameters,
            I18n.t("boards.errors.unknown_tag_names", tag_names: "brand-new"),
          )
        end

        context "when an existing tag is not visible to the user" do
          fab!(:restricted_tag, :tag)

          let(:raw) { { "name" => "Updated", "tag_names" => [restricted_tag.name] } }

          before { Fabricate(:tag_group, permissions: { "staff" => 1 }, tags: [restricted_tag]) }

          it "does not resolve the hidden tag" do
            expect { result }.to raise_error(
              Discourse::InvalidParameters,
              I18n.t("boards.errors.unknown_tag_names", tag_names: restricted_tag.name),
            )
          end
        end
      end

      context "with column changes" do
        let(:raw) do
          {
            "name" => "Updated",
            "columns" => [{ "id" => column.id, "title" => "Renamed" }, { "title" => "New Col" }],
          }
        end

        it "does not update columns" do
          result
          board.reload
          expect(board.columns.count).to eq(1)
          expect(column.reload.title).to eq("Col")
        end
      end

      context "with permission changes" do
        fab!(:new_group, :group)
        let(:raw) { { "acl" => [{ type: "group", id: new_group.id, permission: "manage" }] } }

        it "tracks the permission change history" do
          result
          board.reload
          expect(board.history.first).to have_attributes(
            action: "board_permissions_changed",
            acting_user_id: manager.id,
            board_id: board.id,
            details: {
              "previous_permissions" => {
                "manage" => {
                  "group_ids" => [manage_group.id],
                  "user_ids" => [],
                },
                "owner" => {
                  "group_ids" => [],
                  "user_ids" => [admin.id],
                },
              },
              "new_permissions" => {
                "manage" => {
                  "group_ids" => [new_group.id, Group::AUTO_GROUPS[:admins]],
                  "user_ids" => [],
                },
                "owner" => {
                  "group_ids" => [],
                  "user_ids" => [admin.id],
                },
              },
            },
          )
        end
      end

      context "with constraint changes" do
        fab!(:category)
        fab!(:tag)
        let(:raw) { { "category_ids" => [category.id], "tag_ids" => [tag.id] } }

        it "tracks the constraint change history" do
          result
          board.reload
          expect(board.history.first).to have_attributes(
            action: "board_constraints_changed",
            acting_user_id: manager.id,
            board_id: board.id,
            details: {
              "previous_category_ids" => [],
              "new_category_ids" => [category.id],
              "previous_tag_ids" => [],
              "new_tag_ids" => [tag.id],
            },
          )
        end
      end

      context "when the constraints exclude a card that the user cannot see" do
        fab!(:category)
        fab!(:other_category, :category)
        fab!(:private_category) { Fabricate(:private_category, group: Fabricate(:group)) }
        fab!(:matching_card) do
          Fabricate(:boards_topic_card, board:, column:, topic: Fabricate(:topic, category:))
        end
        fab!(:visible_card) do
          Fabricate(
            :boards_topic_card,
            board:,
            column:,
            topic: Fabricate(:topic, category: other_category),
          )
        end
        fab!(:hidden_card) do
          Fabricate(
            :boards_topic_card,
            board:,
            column:,
            topic: Fabricate(:topic, category: private_category),
          )
        end

        let(:raw) { { "category_ids" => [category.id] } }

        context "when the user can see all cards" do
          let(:dependencies) { { guardian: admin.guardian } }

          it "removes all cards that the constraints exclude" do
            expect { result }.to change { board.cards.ids }.to(contain_exactly(matching_card.id))
          end
        end

        it "removes the visible card" do
          expect { result }.to change { Boards::Card.exists?(visible_card.id) }.to(false)
        end

        it "keeps the card that the user cannot see" do
          expect { result }.not_to change { Boards::Card.exists?(hidden_card.id) }
        end

        it "counts only the visible card" do
          expect(result[:cards_removed_count]).to eq(1)
        end
      end
    end
  end
end
