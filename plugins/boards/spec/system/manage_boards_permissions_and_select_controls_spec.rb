# frozen_string_literal: true

describe "Manage Boards Boards" do
  with_select_controls(false)

  fab!(:admin)
  fab!(:regular_user, :user)
  fab!(:manage_group, :group)
  fab!(:admin_membership, :group_user) { Fabricate(:group_user, group: manage_group, user: admin) }
  fab!(:todo_tag, :tag) { Fabricate(:tag, name: "todo") }

  let(:boards_page) { PageObjects::Pages::BoardsManageBoards.new }
  let(:access_control) { PageObjects::Components::DAccessControl.new }
  let(:toasts) { PageObjects::Components::Toasts.new }

  before do
    enable_current_plugin
    SiteSetting.boards_manage_board_allowed_groups = manage_group.id.to_s
  end

  context "when user is a regular user not in the manage group" do
    fab!(:read_group, :group)
    fab!(:board) do
      board = Fabricate(:boards_board, name: "Visible Board", created_by: admin)
      Fabricate(
        :access_control_list_with_groups,
        target: board,
        permission: "view",
        groups: [read_group],
      )
      board
    end
    fab!(:column) { Fabricate(:boards_column, board: board) }

    before do
      read_group.add(regular_user)
      sign_in(regular_user)
    end

    it "can see the boards list but not management controls" do
      boards_page.visit_page

      expect(boards_page).to have_board_listed("Visible Board")
      expect(boards_page).to have_no_new_board_button
    end
  end

  context "when user is an admin" do
    before { sign_in(admin) }

    it "can manage boards regardless of group membership" do
      boards_page.visit_page
      expect(boards_page).to have_new_board_button
      boards_page.click_new_board
      boards_page.fill_modal_board_name("Admin Board")
      boards_page.save_board_modal

      expect(toasts).to have_success(I18n.t("js.saved"))
      expect(Boards::Board.find_by(name: "Admin Board")).to be_present
    end

    it "creates a column and a new tag when typing a non-existent tag" do
      board = Fabricate(:boards_board, name: "New Tag Board", created_by: admin)

      boards_page.visit_page
      boards_page.click_board("New Tag Board")
      board_component = PageObjects::Components::BoardsBoard.new
      board_component.open_board_menu
      board_component.click_add_column_menu_item

      boards_page.fill_modal_column_title("Backlog")
      boards_page.select_modal_column_tag("brand-new")
      boards_page.save_column_modal

      expect(toasts).to have_success(I18n.t("js.saved"))

      new_tag = Tag.find_by(name: "brand-new")
      expect(new_tag).to be_present

      column = board.reload.columns.find_by(title: "Backlog")
      expect(column.tag_id).to eq(new_tag.id)
    end
  end

  context "with the new select controls" do
    with_select_controls(true)

    before { sign_in(admin) }

    it "persists board tag filter with the new select controls" do
      Fabricate(:tag, name: "a11y")

      boards_page.visit_page
      boards_page.click_new_board
      boards_page.fill_modal_board_name("Accessibility Board")
      boards_page.board_settings_form.field("constraint_type").select("tags")
      boards_page.select_modal_board_tag("a11y")
      boards_page.save_board_modal

      expect(toasts).to have_success(I18n.t("js.saved"))

      board = Boards::Board.find_by(name: "Accessibility Board")
      expect(board).to be_present
      expect(board.tag_ids).to contain_exactly(Tag.find_by(name: "a11y").id)
    end

    describe "for an existing board" do
      let(:trust_level_4_group) { Group.find(Group::AUTO_GROUPS[:trust_level_4]) }

      fab!(:board) do
        Fabricate(
          :boards_board,
          name: "Simple Board",
          created_by: admin,
          additional_manage_groups: [manage_group],
        )
      end

      def open_board_settings
        visit board.url
        board_component = PageObjects::Components::BoardsBoard.new
        board_component.open_board_menu
        board_component.click_board_settings_menu_item
      end

      def open_add_column_modal
        boards_page.visit_page
        boards_page.click_board("Simple Board")
        board_component = PageObjects::Components::BoardsBoard.new
        board_component.open_board_menu
        board_component.click_add_column_menu_item
      end

      it "creates columns with an existing and a new tag, refusing the same tag twice, with the new select controls" do
        open_add_column_modal
        boards_page.fill_modal_column_title("Todo")
        boards_page.select_modal_column_tag(todo_tag.name)
        boards_page.save_column_modal

        expect(toasts).to have_success(I18n.t("js.saved"))
        expect(board.reload.columns.find_by(title: "Todo").tag_id).to eq(todo_tag.id)

        board_component = PageObjects::Components::BoardsBoard.new
        board_component.open_board_menu
        board_component.click_add_column_menu_item
        boards_page.select_modal_column_tag(todo_tag.name)
        boards_page.save_column_modal

        expect(page).to have_content(
          I18n.t("boards.errors.cannot_use_same_tag_multiple_times", tag_name: todo_tag.name),
        )

        open_add_column_modal
        boards_page.fill_modal_column_title("Backlog")
        boards_page.select_modal_column_tag("brand-new")
        boards_page.save_column_modal

        expect(toasts).to have_success(I18n.t("js.saved"))

        new_tag = Tag.find_by(name: "brand-new")
        expect(new_tag).to be_present
        expect(board.reload.columns.find_by(title: "Backlog").tag_id).to eq(new_tag.id)
      end

      it "adds a group and a user to the board with the new select controls" do
        open_board_settings

        access_control.add_group(trust_level_4_group)
        access_control.add_user(regular_user)
        access_control.row(type: "group", id: trust_level_4_group.id).select_permission("manage")
        boards_page.save_board_modal

        expect(toasts).to have_success(I18n.t("js.saved"))
        acl = board.reload.permission_acl
        expect(acl.permission_group_ids("manage")).to include(trust_level_4_group.id)
        expect(acl.user_has_any_permission?(regular_user, %w[view edit manage])).to eq(true)
      end

      it "adds a group from board settings on mobile with the new select controls", mobile: true do
        open_board_settings

        access_control.add_group(trust_level_4_group)
        access_control.row(type: "group", id: trust_level_4_group.id).select_permission("manage")
        boards_page.save_board_modal

        expect(toasts).to have_success(I18n.t("js.saved"))
      end
    end
  end
end
