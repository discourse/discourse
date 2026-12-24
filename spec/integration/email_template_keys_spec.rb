# frozen_string_literal: true

RSpec.describe "Admin::EmailTemplatesController.email_keys" do
  it "uses only existing email templates" do
    Admin::EmailTemplatesController.email_keys.each do |key|
      expect(I18n.t(key)).to_not include("Translation missing")
    end
  end

  it "returns all email templates except security-restricted ones" do
    expected_keys =
      EmailTemplatesFinder.list.reject do |key|
        Admin::EmailTemplatesController.restricted_key?(key)
      end
    expect(Admin::EmailTemplatesController.email_keys).to contain_exactly(*expected_keys)
  end
end
