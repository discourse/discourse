# frozen_string_literal: true

describe "Manage Boards Boards" do
  include ThemeScreenshotMarker

  with_select_controls(false)

  fab!(:admin)
  fab!(:manager, :user)
  fab!(:manage_group, :group)
  fab!(:manager_membership, :group_user) do
    Fabricate(:group_user, group: manage_group, user: manager)
  end
  fab!(:admin_membership, :group_user) { Fabricate(:group_user, group: manage_group, user: admin) }
  fab!(:todo_tag, :tag) { Fabricate(:tag, name: "todo") }

  let(:boards_page) { PageObjects::Pages::BoardsManageBoards.new }
  let(:dialog) { PageObjects::Components::Dialog.new }
  let(:permanently_delete_confirm) { PageObjects::Modals::PermanentlyDeleteConfirm.new }
  let(:access_control) { PageObjects::Components::DAccessControl.new }
  let(:toasts) { PageObjects::Components::Toasts.new }

  before do
    enable_current_plugin
    SiteSetting.boards_manage_board_allowed_groups = manage_group.id.to_s
  end

  context "when user is in the manage group" do
    before { sign_in(manager) }

    it "does not warn about access loss because the creator becomes the owner" do
      boards_page.visit_page
      boards_page.click_new_board
      boards_page.fill_modal_board_name("Self-lockout Board")
      access_control.remove_permission_row(type: "group", id: manage_group.id)
      boards_page.save_board_modal

      expect(boards_page.board_settings_modal).to be_closed
      expect(PageObjects::Components::BoardsBoard.new).to have_name("Self-lockout Board")
    end

    it "offers Remove with the grantee's permissions" do
      boards_page.visit_page
      boards_page.click_new_board
      screenshot_marker(label: "board-access-control", only: :desktop)

      row = access_control.row(type: "group", id: manage_group.id)
      expect(row).to have_available_permission("remove")
      screenshot_marker(label: "board-access-control-open", only: :desktop)
    end

    it "supports the full board lifecycle" do
      boards_page.visit_page
      expect(boards_page).to have_empty_state

      boards_page.click_new_board
      boards_page.fill_modal_board_name("Sprint Board")
      boards_page.toggle_modal_advanced_settings
      boards_page.board_settings_form.field("require_confirmation").toggle
      boards_page.save_board_modal

      expect(toasts).to have_success(I18n.t("js.saved"))

      board = Boards::Board.last
      expect(board.name).to eq("Sprint Board")
      expect(board.require_confirmation).to eq(true)
      expect(board.permission_acl.permission_group_ids("manage")).to contain_exactly(
        Group::AUTO_GROUPS[:admins],
        manage_group.id,
      )

      boards_page.visit_page
      expect(boards_page).to have_board_listed("Sprint Board")

      boards_page.click_board("Sprint Board")
      board_component = PageObjects::Components::BoardsBoard.new
      board_component.open_board_menu
      board_component.click_board_settings_menu_item
      boards_page.fill_modal_board_name("Updated Board")
      boards_page.save_board_modal

      expect(toasts).to have_success(I18n.t("js.saved"))
      expect(board.reload.name).to eq("Updated Board")

      boards_page.visit_page
      expect(boards_page).to have_board_listed("Updated Board")

      boards_page.click_board("Updated Board")
      board_component = PageObjects::Components::BoardsBoard.new
      board_component.open_board_menu
      board_component.click_board_settings_menu_item
      boards_page.delete_from_board_modal
      dialog.click_yes

      expect(boards_page).to have_empty_state
      expect(Boards::Board.count).to eq(0)

      boards_page.click_new_board
      boards_page.save_board_modal
      expect(boards_page.board_settings_form.field("name")).to have_errors("Required")
    end

    it "can add columns to a board" do
      boards_page.visit_page
      boards_page.click_new_board
      boards_page.fill_modal_board_name("Workflow Board")
      boards_page.save_board_modal

      expect(toasts).to have_success(I18n.t("js.saved"))
      toasts.close_button.click
      expect(toasts).to have_no_message

      board_component = PageObjects::Components::BoardsBoard.new
      board_component.open_board_menu
      board_component.click_add_column_menu_item
      boards_page.fill_modal_column_title("To Do")
      boards_page.fill_modal_column_color("C97CF4")
      boards_page.save_column_modal

      expect(toasts).to have_success(I18n.t("js.saved"))
      toasts.close_button.click
      expect(toasts).to have_no_message

      expect(boards_page.column_by_title("To Do")).to have_color("C97CF4")

      board_component.open_board_menu
      board_component.click_add_column_menu_item
      boards_page.fill_modal_column_title("Done")
      boards_page.save_column_modal

      expect(toasts).to have_success(I18n.t("js.saved"))

      board = Boards::Board.last
      expect(board.name).to eq("Workflow Board")
      expect(board.columns.order(:position).pluck(:title)).to eq(["To Do", "Done"])

      expect(boards_page).to have_column("To Do")
      expect(boards_page).to have_column("Done")
      expect(boards_page.column_by_title("To Do")).to have_color("c97cf4")
    end

    it "can delete a column with no cards without confirmation" do
      board = Fabricate(:boards_board, additional_manage_groups: [manage_group])
      column = Fabricate(:boards_column, board: board)
      boards_page.visit_page
      boards_page.click_board(board.name)
      column_component = boards_page.column_by_title(column.title)
      column_component.open_menu
      column_component.click_delete

      expect(toasts).to have_success(I18n.t("js.saved"))
    end

    it "requires confirmation when deleting a column with cards" do
      board = Fabricate(:boards_board, additional_manage_groups: [manage_group])
      column = Fabricate(:boards_column, board: board)
      Fabricate(:boards_card, board: board, column: column)
      boards_page.visit_page
      boards_page.click_board(board.name)
      column_component = boards_page.column_by_title(column.title)
      column_component.open_menu
      column_component.click_delete
      dialog.click_yes

      expect(toasts).to have_success(I18n.t("js.saved"))
    end

    it "requires entering the column name as delete confirmation when deleting a column with more than 5 cards" do
      board = Fabricate(:boards_board, additional_manage_groups: [manage_group])
      column = Fabricate(:boards_column, board: board)
      6.times { Fabricate(:boards_card, board: board, column: column) }
      boards_page.visit_page
      boards_page.click_board(board.name)
      column_component = boards_page.column_by_title(column.title)
      column_component.open_menu
      column_component.click_delete
      permanently_delete_confirm.fill_in_confirmation_phrase(column.title)
      permanently_delete_confirm.click_danger

      expect(toasts).to have_success(I18n.t("js.saved"))
    end

    it "persists board tag filter when creating a board with a tag" do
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

      it "creates a column with a tag" do
        boards_page.visit_page
        boards_page.click_board("Simple Board")
        board_component = PageObjects::Components::BoardsBoard.new
        board_component.open_board_menu
        board_component.click_add_column_menu_item

        boards_page.fill_modal_column_title("Todo")
        boards_page.select_modal_column_tag(todo_tag.name)
        boards_page.save_column_modal

        column = board.reload.columns.find_by(title: "Todo")
        expect(column.tag_id).to eq(todo_tag.id)
      end

      it "uses the tag as the column title when left blank and rejects reuse of that tag" do
        boards_page.visit_page
        boards_page.click_board("Simple Board")
        board_component = PageObjects::Components::BoardsBoard.new
        board_component.open_board_menu
        board_component.click_add_column_menu_item
        boards_page.select_modal_column_tag(todo_tag.name)
        boards_page.save_column_modal

        expect(toasts).to have_success(I18n.t("js.saved"))
        expect(boards_page).to have_column(todo_tag.name)
        toasts.close_button.click
        expect(toasts).to have_no_message

        board_component.open_board_menu
        board_component.click_add_column_menu_item
        boards_page.select_modal_column_tag(todo_tag.name)
        boards_page.save_column_modal
        expect(page).to have_content(
          I18n.t("boards.errors.cannot_use_same_tag_multiple_times", tag_name: todo_tag.name),
        )
      end

      it "warns the user when they are removing Manage permissions from themselves" do
        visit board.url
        board_component = PageObjects::Components::BoardsBoard.new
        board_component.open_board_menu
        board_component.click_board_settings_menu_item
        access_control.remove_permission_row(type: "group", id: manage_group.id)
        boards_page.save_board_modal
        expect(access_control).to have_loss_warning(
          I18n.t("access_control_list.errors.Boards::Board_user_will_lose_permission"),
        )
        access_control.confirm_loss_warning
        expect(boards_page.board_settings_modal).to be_closed
        expect(page).to have_content(I18n.t("js.errors.reasons.forbidden"))
      end

      it "lets the user add a group with Manage permission from board settings on mobile",
         mobile: true do
        visit board.url
        board_component = PageObjects::Components::BoardsBoard.new
        board_component.open_board_menu
        board_component.click_board_settings_menu_item

        access_control.add_group(trust_level_4_group)
        access_control.row(type: "group", id: trust_level_4_group.id).select_permission("manage")
        boards_page.save_board_modal

        expect(toasts).to have_success(I18n.t("js.saved"))
      end
    end
  end
end
