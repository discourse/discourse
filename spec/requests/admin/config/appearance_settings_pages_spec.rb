# frozen_string_literal: true

RSpec.describe "Admin appearance settings pages" do
  fab!(:admin)
  fab!(:moderator)
  fab!(:user)

  def expect_staff_only(path)
    { admin => 200, moderator => 200, user => 404 }.each do |viewer, status|
      sign_in(viewer)
      get path
      expect(response.status).to eq(status), "#{viewer.username}: #{path}"
    end
  end

  # parity: interface.access.staff-shell
  it "serves the interface settings page to staff but not to users" do
    expect_staff_only("/admin/config/interface")
  end

  # parity: navigation.access.staff-shell
  it "serves the navigation settings page to staff but not to users" do
    expect_staff_only("/admin/config/navigation")
  end
end
