# frozen_string_literal: true

RSpec.describe "Admin appearance settings pages" do
  fab!(:admin)
  fab!(:moderator)
  fab!(:user)

  def expect_staff_redirect(path, target)
    [admin, moderator].each do |staff|
      sign_in(staff)
      get path
      expect(response).to redirect_permanently_to(target)
    end

    sign_in(user)
    get path
    expect(response.status).to eq(404)
  end

  # parity: interface.access.staff-shell
  it "redirects staff from the interface settings page and hides it from users" do
    expect_staff_redirect(
      "/admin/config/interface",
      "/admin/features/appearance/interface-and-layout/settings",
    )
  end

  # parity: navigation.access.staff-shell
  it "redirects staff from the navigation settings page and hides it from users" do
    expect_staff_redirect(
      "/admin/config/navigation",
      "/admin/features/appearance/interface-and-layout/navigation",
    )
  end
end
