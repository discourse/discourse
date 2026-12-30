# frozen_string_literal: true

RSpec.describe IncomingEmail do
  describe ".addressed_to_user" do
    fab!(:user) { Fabricate(:user, email: "alice@acme-widgets.com") }
    fab!(:incoming_email) do
      Fabricate(
        :incoming_email,
        from_address: "support@company.example",
        to_addresses: "bob@company.example;Alice@Acme-Widgets.com",
      )
    end

    it "returns incoming emails where the user is one of the recipients" do
      expect(IncomingEmail.addressed_to_user(user)).to contain_exactly(incoming_email)
    end

    it "returns incoming emails where the user is one of the cc recipients" do
      incoming_email.update!(
        to_addresses: "bob@company.example",
        cc_addresses: "alice@acme-widgets.com",
      )

      expect(IncomingEmail.addressed_to_user(user)).to contain_exactly(incoming_email)
    end

    it "does not treat an address that only contains the user's address as a substring as involved" do
      expect(
        IncomingEmail.addressed_to_user(Fabricate(:user, email: "ice@acme-widgets.com")),
      ).to be_empty
    end

    it "does not treat a wildcard address as involved" do
      expect(
        IncomingEmail.addressed_to_user(Fabricate(:user, email: "%@acme-widgets.co")),
      ).to be_empty
    end
  end
end
