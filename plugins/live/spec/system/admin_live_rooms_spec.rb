# frozen_string_literal: true

describe "Admin live rooms" do
  fab!(:admin)
  fab!(:creator, :user)
  fab!(:room) { Fabricate(:live_room, name: "Town hall", creator:) }

  let(:user_card) { PageObjects::Components::UserCard.new }

  before do
    SiteSetting.live_enabled = true
    sign_in(admin)
  end

  # parity: plugin-live.rooms.list.creator
  it "shows the room creator and opens their user card" do
    visit("/admin/plugins/live/live-rooms")

    creator_link = find(".live-rooms__creator-link", text: creator.username)
    creator_link.click

    expect(user_card).to be_showing_user(creator.username)
  end

  # parity: plugin-live.rooms.list
  # parity: plugin-live.rooms.delete
  it "lists rooms and deletes one after confirmation" do
    room_id = room.id
    visit("/admin/plugins/live/live-rooms")
    expect(page).to have_css(".live-rooms__name-link", text: "Town hall")

    find(".live-rooms__controls .fk-d-menu__trigger").click
    find(".live-rooms__delete").click
    PageObjects::Components::Dialog.new.click_danger

    expect(page).to have_no_css(".live-rooms__name-link", text: "Town hall")
    expect(Live::Room.exists?(room_id)).to eq(false)
  end

  # parity: plugin-live.dashboard
  it "shows session totals and top rooms on the Reports tab" do
    Fabricate(:live_session, room:, user: creator, joined_at: 2.hours.ago, left_at: 1.hour.ago)

    visit("/admin/plugins/live/live-dashboard")

    expect(page).to have_css(".live-dashboard__card-value", text: "1")
    expect(page).to have_css(".live-dashboard__rooms-table", text: "Town hall")
  end

  # parity: plugin-live.recordings.list
  it "lists recordings on the Recordings tab" do
    Live::Recording.create!(
      room:,
      started_by: creator,
      egress_id: "EG_1",
      status: :completed,
      filepath: "live/town-hall",
      started_at: 1.hour.ago,
      ended_at: 59.minutes.ago,
    )

    visit("/admin/plugins/live/live-recordings")

    expect(page).to have_css(".live-recordings__room", text: "Town hall")
    expect(page).to have_css(".live-recordings__requester", text: creator.username)
  end
end
